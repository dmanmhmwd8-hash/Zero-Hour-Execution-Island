extends Node3D
## GameWorld: builds the island (prison, courtyard, harbor, lighthouse shore),
## spawns players, guards, items and the escape boat, and runs gameplay rules.

const SPAWN_POINTS: Array[Vector3] = [
	Vector3(-63, 0.3, -5), Vector3(-53, 0.3, -5),
	Vector3(-63, 0.3, 5), Vector3(-53, 0.3, 5),
]
const DOCK_POS: Vector3 = Vector3(60, -0.6, 0)
const LANDING_DOCK: Vector3 = Vector3(183, 0.3, 40)
const INFO_FILES: Dictionary = {
	"info_1": {"title": "سجل الحارس", "pos": Vector3(-46, 1.05, 4)},
	"info_2": {"title": "خريطة الدوريات", "pos": Vector3(20, 1.05, 8)},
	"info_3": {"title": "دفتر قائد الميناء", "pos": Vector3(41.3, 1.05, 6.6)},
	"info_4": {"title": "مذكرة سجين قديم", "pos": Vector3(-66, 1.05, -7)},
}

var campaign: CampaignManager
var hud: HUD
var boat: EscapeBoat
var players: Dictionary = {}  # peer id -> GamePlayer
var guards: Array[Guard] = []
var item_nodes: Dictionary = {}  # item id -> Node3D pickup (or dropped node list)
var info_nodes: Dictionary = {}
var doors: Dictionary = {}  # door id -> {body, base_pos, open}
var lamps: Array[Dictionary] = []
var _materials: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _world_env: WorldEnvironment
var _fog_base: float = 0.008
var _moon: DirectionalLight3D
var _lockdown_body: StaticBody3D = null
var _ended: bool = false
var _alarm_sync_timer: float = 0.0
var _objective_done_guard: bool = false
var _current_day: int = 1
var _fog_event: bool = false
var _power_outage: bool = false
var _security_boost: float = 0.0
var vfx: VFXManager = null
var _sea_mesh: Node3D = null
var _lighthouse_pivot: Node3D = null
var _models_used: Dictionary = {}  # real model id -> instance count
## Real CC0 Poly Haven PBR texture used for each generated HD material id.
const REAL_TEXTURE_FOR_HD: Dictionary = {
	"sand": "coast_rock",
	"concrete": "concrete",
	"rusty_metal": "rusty_metal",
	"wood_plank": "wood_plank",
	"wet_stone": "mud",
	"moss_rock": "moss_rock",
	"cargo_red": "rusty_metal",
	"cargo_blue": "rusty_metal",
}
## Real GLB/GLTF model used for each escape item pickup.
const ITEM_MODELS: Dictionary = {
	"bolt_cutters": {"id": "bolt_cutters", "scale": 0.42, "y": -0.06, "rot": 0.4},
	"fuel_canister": {"id": "jerrycan", "scale": 0.8, "y": -0.23, "rot": 0.0},
	"oars_lifejackets": {"id": "life_jacket", "scale": 0.4, "y": -0.02, "rot": 0.5},
	"boat_key": {"id": "crate_wood", "scale": 0.5, "y": -0.2, "rot": 0.3},
}
## HD materials (generated in CI) mapped to the base color of the procedural material.
const HD_MATERIAL_COLORS: Dictionary = {
	"sand": Color(0.2, 0.21, 0.2),
	"concrete": Color(0.36, 0.38, 0.41),
	"rusty_metal": Color(0.3, 0.31, 0.33),
	"wood_plank": Color(0.34, 0.27, 0.18),
	"wet_stone": Color(0.025, 0.075, 0.14),
	"moss_rock": Color(0.22, 0.22, 0.24),
	"cargo_red": Color(0.35, 0.2, 0.18),
	"cargo_blue": Color(0.18, 0.28, 0.35),
}


func _ready() -> void:
	GameState.game_world = self
	GameState.session_active = true
	_rng.seed = NetworkManager.rng_seed
	_current_day = GameState.day
	_build_environment()
	_build_prison()
	_build_courtyard()
	_build_harbor()
	_build_lighthouse()
	_decorate_island()
	_spawn_boat()
	_spawn_players()
	_spawn_guards()
	_create_info_files()
	vfx = VFXManager.new()
	vfx.name = "VFX"
	add_child(vfx)
	vfx.setup(self, String(SaveSystem.graphics_profile().get("graphics", "medium")))
	AudioManager.play_ambience("sea_waves")
	campaign = CampaignManager.new()
	add_child(campaign)
	hud = HUD.new()
	add_child(hud)
	hud.setup(self, GameState.local_player, campaign)
	EventDirector.event_started.connect(_on_event_started)
	EventDirector.event_ended.connect(_on_event_ended)
	NetworkManager.server_closed.connect(_on_server_closed)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	start_day(_current_day, false)


# ===========================================================================
# Day flow
# ===========================================================================

func start_day(day_number: int, is_retry: bool) -> void:
	_current_day = day_number
	GameState.day = day_number
	GameState.reset_temporary()
	GameState.day_started.emit(day_number)
	_ended = false
	_objective_done_guard = false
	_fog_event = false
	_power_outage = false
	_security_boost = 0.0
	_clear_lockdown()
	_restore_lights()
	_set_fog(false)
	EventDirector.reset(NetworkManager.rng_seed + day_number * 7919, day_number)
	_rng.seed = NetworkManager.rng_seed + day_number * 7919

	# Reset the boat's temporary state but keep installed items.
	if boat != null:
		boat.reset_for_retry()
		boat.global_position = DOCK_POS
		boat.rotation.y = -PI / 2.0

	# Teleport every player back to their cell.
	var idx := 0
	for pid in players:
		var p: GamePlayer = players[pid]
		if p == null or not is_instance_valid(p):
			continue
		p.seated_boat = null
		p.boat_role = ""
		p.global_position = SPAWN_POINTS[idx % SPAWN_POINTS.size()]
		p._target_pos = p.global_position
		p.velocity = Vector3.ZERO
		if p.downed:
			p.rpc("_rpc_revived")
		# Items already collected in earlier days stay available to carry again.
		if is_retry and p.is_local and p.inventory.held_item != "":
			p.inventory.held_item = ""
			p._update_hand_mesh()
			p.inventory_changed.emit()
		idx += 1

	# Reset guards to the start of their patrol.
	for g in guards:
		if g != null and is_instance_valid(g):
			g.awareness.clear()
			g.target_player = null
			g.waypoint_index = 0
			g.state = Guard.State.PATROL
			g._change_state(Guard.State.PATROL, 0.0)
			g.global_position = g._target_pos if g._target_pos != Vector3.ZERO else g.global_position

	_spawn_items()
	campaign.start_day(day_number, is_retry)
	AudioManager.play_music("planning" if day_number < 7 else "escape")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func accepts_player_input() -> bool:
	return not _ended and campaign != null and campaign.intro_time <= 0.0



# ===========================================================================
# Environment building
# ===========================================================================

func _hd_material_for(color: Color) -> String:
	var best := ""
	var best_dist := 0.035
	for id in HD_MATERIAL_COLORS:
		var ref: Color = HD_MATERIAL_COLORS[id]
		var d := absf(ref.r - color.r) + absf(ref.g - color.g) + absf(ref.b - color.b)
		if d < best_dist:
			best_dist = d
			best = String(id)
	return best


func model_usage() -> Dictionary:
	return _models_used.duplicate()


## Spawn a real GLB/GLTF model. When the real asset pack is missing the old
## procedural box is used instead (visual fallback), and the optional static
## collider keeps the exact old box so gameplay and AI stay unchanged.
func _spawn_model(id: String, model_pos: Vector3, rot_y: float = 0.0, scale_f: float = 1.0, col_center: Vector3 = Vector3.INF, col_size: Vector3 = Vector3.ZERO, fallback_color: Color = Color(0.3, 0.26, 0.2), far_fade: float = 0.0) -> Node3D:
	var inst: Node3D = null
	if AssetLibrary != null and AssetLibrary.has_method("instantiate_model"):
		inst = AssetLibrary.instantiate_model(id)
	if inst == null:
		if col_size != Vector3.ZERO and col_center != Vector3.INF:
			return _box(col_center, col_size, fallback_color)
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.8, 0.8, 0.8)
		mi.mesh = box
		mi.material_override = _mat(fallback_color)
		add_child(mi)
		mi.position = model_pos
		mi.rotation.y = rot_y
		return mi
	var holder := Node3D.new()
	holder.name = "Real_" + id
	add_child(holder)
	holder.position = model_pos
	holder.rotation.y = rot_y
	inst.scale = Vector3.ONE * scale_f
	holder.add_child(inst)
	if far_fade > 0.0:
		for m in inst.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).visibility_range_end = far_fade
	if col_size != Vector3.ZERO and col_center != Vector3.INF:
		var body := StaticBody3D.new()
		body.name = "Collider"
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = col_size
		cs.shape = shape
		body.add_child(cs)
		body.position = col_center - model_pos
		holder.add_child(body)
	_models_used[id] = int(_models_used.get(id, 0)) + 1
	return holder


func _real_material_for(hd_id: String) -> String:
	return String(REAL_TEXTURE_FOR_HD.get(hd_id, ""))


func _mat(color: Color, emission: float = 0.0, roughness: float = 0.9) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f" % [color.to_html(), emission, roughness]
	if _materials.has(key):
		return _materials[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	else:
		# Prefer real CC0 PBR textures (Poly Haven) when downloaded, then the
		# generated HD pack, then the plain color.
		var hd_id := _hd_material_for(color)
		var real_id := _real_material_for(hd_id)
		var real_albedo: Texture2D = null
		if real_id != "" and AssetLibrary != null and AssetLibrary.real_available:
			real_albedo = AssetLibrary.real_texture(real_id, "albedo", 1024)
		if real_albedo != null:
			m.albedo_texture = real_albedo
			m.albedo_color = color.lightened(0.35)
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3(0.12, 0.12, 0.12)
			var real_nrm: Texture2D = AssetLibrary.real_texture(real_id, "normal", 1024)
			if real_nrm != null:
				m.normal_enabled = true
				m.normal_texture = real_nrm
				m.normal_scale = 0.8
			var real_rough: Texture2D = AssetLibrary.real_texture(real_id, "roughness", 512)
			if real_rough != null:
				m.roughness_texture = real_rough
				m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				m.roughness = 1.0
		elif hd_id != "" and AssetLibrary != null and AssetLibrary.available:
			var albedo: Texture2D = AssetLibrary.load_texture(hd_id, "albedo", 1024)
			if albedo != null:
				m.albedo_texture = albedo
				m.albedo_color = color.lightened(0.35)
				m.uv1_triplanar = true
				m.uv1_world_triplanar = true
				m.uv1_scale = Vector3(0.12, 0.12, 0.12)
				var nrm: Texture2D = AssetLibrary.load_texture(hd_id, "normal", 1024)
				if nrm != null:
					m.normal_enabled = true
					m.normal_texture = nrm
					m.normal_scale = 0.7
	_materials[key] = m
	return m


func _box(pos: Vector3, size: Vector3, color: Color, collide: bool = true, emission: float = 0.0, roughness: float = 0.9) -> Node3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color, emission, roughness)
	if not collide:
		add_child(mi)
		mi.position = pos
		return mi
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.add_child(mi)
	add_child(body)
	body.position = pos
	return body


func _lamp(pos: Vector3, color: Color, energy: float, rng: float, group: String, spot_dir: Vector3 = Vector3.ZERO, with_pole: bool = true) -> void:
	if with_pole:
		_box(Vector3(pos.x, 2.2, pos.z), Vector3(0.16, 4.4, 0.16), Color(0.12, 0.13, 0.15))
		if AssetLibrary != null and AssetLibrary.real_available:
			_spawn_model("lantern", Vector3(pos.x, pos.y - 0.55, pos.z), 0.0, 1.45, Vector3.INF, Vector3.ZERO, Color(0.16, 0.17, 0.2))
		else:
			_box(Vector3(pos.x, 4.45, pos.z), Vector3(0.7, 0.12, 0.7), Color(0.16, 0.17, 0.2))
			_box(Vector3(pos.x, 4.35, pos.z), Vector3(0.5, 0.1, 0.5), color, false, 2.5)
	var light: Light3D
	if spot_dir != Vector3.ZERO:
		var s := SpotLight3D.new()
		s.spot_range = rng
		s.spot_angle = 38.0
		s.light_energy = energy
		s.light_color = color
		s.shadow_enabled = false
		add_child(s)
		s.position = pos
		var target := pos + spot_dir
		s.look_at(target, Vector3.UP)
		light = s
	else:
		var o := OmniLight3D.new()
		o.omni_range = rng
		o.light_energy = energy
		o.light_color = color
		o.shadow_enabled = false
		add_child(o)
		o.position = pos
		light = o
	lamps.append({"light": light, "energy": energy, "group": group})


func _build_environment() -> void:
	_world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.025, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.38, 0.55)
	env.ambient_light_energy = 0.55
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.14, 0.22)
	env.fog_density = _fog_base
	env.fog_sky_affect = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	# 8K night panorama from the HD pack replaces the flat background color.
	var sky_tex: Texture2D = AssetLibrary.sky_texture("night", 2048) if AssetLibrary != null else null
	if sky_tex != null:
		var sky_mat := PanoramaSkyMaterial.new()
		sky_mat.panorama = sky_tex
		var sky := Sky.new()
		sky.sky_material = sky_mat
		env.background_mode = Environment.BG_SKY
		env.sky = sky
	_world_env.environment = env
	add_child(_world_env)

	_moon = DirectionalLight3D.new()
	_moon.light_color = Color(0.62, 0.72, 1.0)
	_moon.light_energy = 0.42
	_moon.rotation_degrees = Vector3(-52, 35, 0)
	_moon.shadow_enabled = bool(SaveSystem.settings.get("shadows", true))
	add_child(_moon)

	# Sea plane and main island.
	_sea_mesh = _box(Vector3(120, -1.3, 30), Vector3(520, 0.6, 420), Color(0.025, 0.075, 0.14), true, 0.0, 0.25)
	_box(Vector3(-10, -0.5, 0), Vector3(130, 1.0, 100), Color(0.2, 0.21, 0.2), true, 0.0, 0.95)
	# Shoreline rocks that keep players on land except at the dock.
	_box(Vector3(55.6, 0.8, -22), Vector3(1.2, 1.6, 36), Color(0.17, 0.17, 0.19), true, 0.0, 0.95)
	_box(Vector3(55.6, 0.8, 22), Vector3(1.2, 1.6, 36), Color(0.17, 0.17, 0.19), true, 0.0, 0.95)
	# Decorative coastal rocks.
	var rock_spots: Array[Vector3] = [
		Vector3(56, 0.3, -34), Vector3(50, 0.3, 42), Vector3(-60, 0.3, 44),
		Vector3(-72, 0.3, -42), Vector3(20, 0.3, -46), Vector3(30, 0.3, 46),
	]
	var rock_i := 0
	for rp in rock_spots:
		var rock_id := "rock_cluster" if rock_i % 2 == 0 else "rock_coast"
		var rock_scale := 1.35 if rock_i % 2 == 0 else 2.3
		_spawn_model(rock_id, Vector3(rp.x, -0.55, rp.z), float(rock_i) * 1.1, rock_scale, rp, Vector3(4.0, 1.8, 3.4), Color(0.22, 0.22, 0.24), 75.0)
		rock_i += 1


func _room(c: Vector3, s: Vector3, color: Color, door_side: String, gap_pos: float = 0.0) -> void:
	var w := s.x
	var h := s.y
	var d := s.z
	var t := 0.24
	var y := h * 0.5
	var wall_col := color.lightened(0.06)
	var gap_w := 1.9
	for side in ["north", "south"]:
		var zpos := c.z - d * 0.5 if side == "north" else c.z + d * 0.5
		if side == door_side:
			var gx := c.x + gap_pos
			var len1 := (gx - gap_w * 0.5) - (c.x - w * 0.5)
			if len1 > 0.1:
				_box(Vector3(c.x - w * 0.5 + len1 * 0.5, y, zpos), Vector3(len1, h, t), wall_col)
			var len2 := (c.x + w * 0.5) - (gx + gap_w * 0.5)
			if len2 > 0.1:
				_box(Vector3(gx + gap_w * 0.5 + len2 * 0.5, y, zpos), Vector3(len2, h, t), wall_col)
		else:
			_box(Vector3(c.x, y, zpos), Vector3(w, h, t), wall_col)
	for side in ["west", "east"]:
		var xpos := c.x - w * 0.5 if side == "west" else c.x + w * 0.5
		if side == door_side:
			var gz := c.z + gap_pos
			var len1 := (gz - gap_w * 0.5) - (c.z - d * 0.5)
			if len1 > 0.1:
				_box(Vector3(xpos, y, c.z - d * 0.5 + len1 * 0.5), Vector3(t, h, len1), wall_col)
			var len2 := (c.z + d * 0.5) - (gz + gap_w * 0.5)
			if len2 > 0.1:
				_box(Vector3(xpos, y, gz + gap_w * 0.5 + len2 * 0.5), Vector3(t, h, len2), wall_col)
		else:
			_box(Vector3(xpos, y, c.z), Vector3(t, h, d), wall_col)
	_box(Vector3(c.x, h + 0.1, c.z), Vector3(w + 0.3, 0.2, d + 0.3), color.darkened(0.3))


func _build_prison() -> void:
	var wall := Color(0.36, 0.38, 0.41)
	var h := 3.2
	_box(Vector3(-56, 0.05, 0), Vector3(24, 0.1, 16), Color(0.22, 0.23, 0.24))
	# Outer walls.
	_box(Vector3(-68, h * 0.5, 0), Vector3(0.4, h, 16), wall)
	_box(Vector3(-56, h * 0.5, -8), Vector3(24, h, 0.4), wall)
	_box(Vector3(-56, h * 0.5, 8), Vector3(24, h, 0.4), wall)
	_box(Vector3(-44, h * 0.5, -4.8), Vector3(0.4, h, 6.4), wall)
	_box(Vector3(-44, h * 0.5, 4.8), Vector3(0.4, h, 6.4), wall)
	# Corridor walls with cell door gaps.
	for zs in [-1.6, 1.6]:
		_box(Vector3(-65.925, h * 0.5, zs), Vector3(4.15, h, 0.3), wall)
		_box(Vector3(-58.0, h * 0.5, zs), Vector3(8.3, h, 0.3), wall)
		_box(Vector3(-48.075, h * 0.5, zs), Vector3(8.15, h, 0.3), wall)
	# Cell divider walls.
	_box(Vector3(-58, h * 0.5, -4.8), Vector3(0.3, h, 6.4), wall)
	_box(Vector3(-58, h * 0.5, 4.8), Vector3(0.3, h, 6.4), wall)
	# Roof.
	_box(Vector3(-56, h + 0.2, 0), Vector3(24.4, 0.3, 16.4), wall.darkened(0.35))

	# Cell doors (sliding bars).
	var door_specs: Dictionary = {
		"cell_n1": {"x": -63.0, "z": -1.6},
		"cell_n2": {"x": -53.0, "z": -1.6},
		"cell_s1": {"x": -63.0, "z": 1.6},
		"cell_s2": {"x": -53.0, "z": 1.6},
	}
	for id in door_specs:
		var spec: Dictionary = door_specs[id]
		var body := _box(Vector3(spec["x"], 1.45, spec["z"]), Vector3(1.7, 2.7, 0.14), Color(0.5, 0.53, 0.58), true, 0.0, 0.45) as StaticBody3D
		doors[id] = {"body": body, "base_pos": body.position, "open": false}
		var inside_z: float = float(spec["z"]) + (2.0 if float(spec["z"]) < 0.0 else -2.0)
		var area := _make_interactable(
			Vector3(spec["x"], 1.3, inside_z), Vector3(1.7, 2.2, 0.5),
			id, "افتح باب الزنزانة", "door",
			func(player): _on_door_interact(id, player),
			Callable(),
			func(_player): return "أغلق باب الزنزانة" if bool(doors[id]["open"]) else "افتح باب الزنزانة"
		)
		area.name = "DoorInteract_" + id

	# Guard desk and a few props inside the corridor.
	_spawn_model("crate_military", Vector3(-46, 0.05, 4.5), 0.0, 1.75, Vector3(-46, 0.45, 4.5), Vector3(2.2, 0.9, 0.9), Color(0.3, 0.24, 0.17))
	_spawn_model("barrel_metal", Vector3(-46, 0.05, 3.4), 0.6, 0.95, Vector3(-46, 0.5, 3.4), Vector3(0.6, 0.9, 0.6), Color(0.2, 0.22, 0.25))
	_lamp(Vector3(-62, 2.9, 0), Color(1.0, 0.88, 0.66), 1.1, 7.0, "prison", Vector3.ZERO, false)
	_lamp(Vector3(-50, 2.9, 0), Color(1.0, 0.88, 0.66), 1.1, 7.0, "prison", Vector3.ZERO, false)


func _build_courtyard() -> void:
	var fence := Color(0.3, 0.31, 0.33)
	_box(Vector3(-7, 1.6, -22), Vector3(74, 3.2, 0.4), fence)
	_box(Vector3(-7, 1.6, 22), Vector3(74, 3.2, 0.4), fence)
	_box(Vector3(30, 1.6, -12.5), Vector3(0.4, 3.2, 19), fence)
	_box(Vector3(30, 1.6, 12.5), Vector3(0.4, 3.2, 19), fence)
	_box(Vector3(-44, 1.6, -15), Vector3(0.4, 3.2, 14), fence)
	_box(Vector3(-44, 1.6, 15), Vector3(0.4, 3.2, 14), fence)

	# Buildings.
	_room(Vector3(16, 0, 16), Vector3(12, 4, 8), Color(0.35, 0.36, 0.34), "north", 0.0)    # warehouse
	_room(Vector3(-24, 0, 14), Vector3(12, 4, 8), Color(0.38, 0.36, 0.35), "north", 0.0)  # administration
	_room(Vector3(6, 0, -19), Vector3(6, 3, 4), Color(0.3, 0.32, 0.33), "north", 0.0)    # power room

	# Military vehicles and crates.
	_box(Vector3(-8, 0.9, -17), Vector3(2.4, 1.8, 4.8), Color(0.22, 0.27, 0.2))
	_box(Vector3(-15, 0.75, -16), Vector3(2.2, 1.5, 4.0), Color(0.24, 0.28, 0.22))
	_spawn_model("crate_wood", Vector3(22, 0.0, -18), 0.25, 1.35, Vector3(22, 0.4, -18), Vector3(1.2, 0.8, 1.2), Color(0.3, 0.26, 0.2))
	_spawn_model("crate_old", Vector3(23.5, 0.0, -18), 1.4, 1.0, Vector3(23.5, 0.4, -18), Vector3(1.2, 0.8, 1.2), Color(0.3, 0.26, 0.2))
	_spawn_model("crate_military", Vector3(-36, 0.0, 10), 0.2, 0.8, Vector3(-36, 0.4, 10), Vector3(1.0, 0.8, 1.0), Color(0.3, 0.26, 0.2))
	_spawn_model("crate_army", Vector3(-34.5, 0.05, 11.5), 0.9, 0.9, Vector3(-34.5, 0.4, 11.5), Vector3(1.0, 0.8, 1.0), Color(0.32, 0.28, 0.22))
	_spawn_model("barrels_wood", Vector3(-42.5, 0.05, -3.0), 0.3, 1.05, Vector3(-42.5, 0.55, -3.0), Vector3(0.85, 1.05, 0.85), Color(0.26, 0.21, 0.15))

	# Watchtowers at the corners.
	_watchtower(Vector3(30, 0, -22))
	_watchtower(Vector3(30, 0, 22))
	_watchtower(Vector3(-44, 0, -22))

	# Street lamps and a couple of floodlights.
	_lamp(Vector3(-28, 4.2, -6), Color(1.0, 0.86, 0.62), 1.5, 14.0, "yard")
	_lamp(Vector3(4, 4.2, -6), Color(1.0, 0.86, 0.62), 1.5, 14.0, "yard")
	_lamp(Vector3(24, 4.2, 6), Color(1.0, 0.86, 0.62), 1.5, 14.0, "yard")
	_lamp(Vector3(-14, 4.2, 8), Color(1.0, 0.86, 0.62), 1.5, 14.0, "yard")
	_lamp(Vector3(-40, 4.4, 0), Color(0.85, 0.92, 1.0), 2.2, 22.0, "yard", Vector3(1, -0.45, 0))
	_lamp(Vector3(29, 4.4, 0), Color(0.85, 0.92, 1.0), 2.2, 22.0, "yard", Vector3(-1, -0.45, 0))
	# Crate + document marker in the courtyard.
	_spawn_model("crate_wood", Vector3(20, 0.0, 8), 0.0, 0.85, Vector3(20, 0.4, 8), Vector3(0.8, 0.8, 0.8), Color(0.3, 0.26, 0.2))


func _watchtower(base: Vector3) -> void:
	var col := Color(0.28, 0.29, 0.31)
	_box(base + Vector3(-1.2, 2.0, -1.2), Vector3(0.35, 4.0, 0.35), col)
	_box(base + Vector3(1.2, 2.0, -1.2), Vector3(0.35, 4.0, 0.35), col)
	_box(base + Vector3(-1.2, 2.0, 1.2), Vector3(0.35, 4.0, 0.35), col)
	_box(base + Vector3(1.2, 2.0, 1.2), Vector3(0.35, 4.0, 0.35), col)
	_box(base + Vector3(0, 4.15, 0), Vector3(3.4, 0.3, 3.4), col)
	_box(base + Vector3(0, 5.2, -1.6), Vector3(3.4, 1.4, 0.2), col)
	_box(base + Vector3(0, 5.2, 1.6), Vector3(3.4, 1.4, 0.2), col)
	_box(base + Vector3(-1.6, 5.2, 0), Vector3(0.2, 1.4, 3.4), col)
	_box(base + Vector3(1.6, 5.2, 0), Vector3(0.2, 1.4, 3.4), col)
	_box(base + Vector3(0, 6.05, 0), Vector3(4.0, 0.25, 4.0), col.darkened(0.25))


func _build_harbor() -> void:
	# Dock.
	_box(Vector3(56, 0.15, 0), Vector3(8, 0.3, 8), Color(0.34, 0.27, 0.18))
	_box(Vector3(52, 0.35, -3.6), Vector3(0.5, 0.7, 0.5), Color(0.2, 0.18, 0.15))
	_box(Vector3(52, 0.35, 3.6), Vector3(0.5, 0.7, 0.5), Color(0.2, 0.18, 0.15))
	_room(Vector3(34, 0, -14), Vector3(10, 3.5, 8), Color(0.32, 0.34, 0.36), "east", 0.0)   # boat shed
	_room(Vector3(40, 0, 8), Vector3(8, 3.5, 6), Color(0.42, 0.4, 0.34), "north", 0.0)     # harbor office
	# Containers and crates.
	_box(Vector3(48, 1.3, -12), Vector3(6, 2.6, 2.6), Color(0.35, 0.2, 0.18))
	_box(Vector3(48, 1.3, 14), Vector3(6, 2.6, 2.6), Color(0.18, 0.28, 0.35))
	_spawn_model("crate_wood", Vector3(42, 0.05, 0), 0.3, 1.1, Vector3(42, 0.45, 0), Vector3(1.0, 0.9, 1.0), Color(0.3, 0.26, 0.2))
	_spawn_model("barrels_wood", Vector3(43.2, 0.0, 1.2), 1.1, 0.72, Vector3(43.2, 0.35, 1.2), Vector3(0.8, 0.7, 0.8), Color(0.32, 0.28, 0.22))
	_spawn_model("barrels_wood", Vector3(53.6, 0.3, 5.0), 0.4, 1.05, Vector3.INF, Vector3.ZERO, Color(0.3, 0.26, 0.2))
	_spawn_model("lifebuoy", Vector3(51.7, 0.95, 3.95), 0.5, 1.1, Vector3.INF, Vector3.ZERO, Color(0.8, 0.25, 0.2))
	# Document marker inside the harbor office.
	_spawn_model("crate_wood", Vector3(41.3, 0.0, 6.6), 0.4, 0.75, Vector3(41.3, 0.4, 6.6), Vector3(0.7, 0.7, 0.7), Color(0.3, 0.26, 0.2))
	# Document marker inside cell N1.
	_spawn_model("crate_army", Vector3(-66, 0.0, -7), 0.2, 0.75, Vector3(-66, 0.4, -7), Vector3(0.6, 0.7, 0.6), Color(0.3, 0.26, 0.2))
	# Lamps.
	_lamp(Vector3(36, 4.2, 4), Color(1.0, 0.86, 0.62), 1.6, 15.0, "harbor")
	_lamp(Vector3(46, 4.2, -4), Color(1.0, 0.86, 0.62), 1.6, 15.0, "harbor")
	_lamp(Vector3(56, 4.4, 0), Color(0.85, 0.95, 1.0), 2.0, 20.0, "harbor", Vector3(-1, -0.5, 0))
	# Real rocks in the water between the island and the lighthouse.
	var water_rocks: Array[Vector3] = [Vector3(95, -0.3, 12), Vector3(120, -0.3, 62), Vector3(140, -0.3, 20), Vector3(165, -0.3, 70)]
	var wi := 0
	for rock in water_rocks:
		_spawn_model("rock_coast" if wi % 2 == 0 else "rock_boulder", Vector3(rock.x, -0.6, rock.z), float(wi) * 1.7, 2.6, rock, Vector3(5, 2.2, 4), Color(0.18, 0.18, 0.2), 120.0)
		wi += 1


func _build_lighthouse() -> void:
	_box(Vector3(205, -0.5, 45), Vector3(46, 1.0, 42), Color(0.2, 0.21, 0.19))
	# Lighthouse tower.
	var tower := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 2.2
	cyl.bottom_radius = 3.2
	cyl.height = 16.0
	tower.mesh = cyl
	tower.position = Vector3(205, 8.0, 52)
	tower.material_override = _mat(Color(0.75, 0.73, 0.68))
	add_child(tower)
	var col := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cyl_shape := CylinderShape3D.new()
	cyl_shape.radius = 3.2
	cyl_shape.height = 16.0
	shape.shape = cyl_shape
	col.add_child(shape)
	add_child(col)
	col.position = Vector3(205, 8.0, 52)
	# Lantern room and rotating beacon light.
	_box(Vector3(205, 16.6, 52), Vector3(3.4, 1.4, 3.4), Color(1.0, 0.9, 0.6), true, 0.5, 0.4)
	var beacon := OmniLight3D.new()
	beacon.position = Vector3(205, 17.4, 52)
	beacon.light_color = Color(1.0, 0.9, 0.65)
	beacon.light_energy = 3.5
	beacon.omni_range = 70.0
	add_child(beacon)
	lamps.append({"light": beacon, "energy": 3.5, "group": "lighthouse"})
	# Rotating lighthouse beam that sweeps over the bay at night.
	_lighthouse_pivot = Node3D.new()
	_lighthouse_pivot.name = "LighthouseBeamPivot"
	_lighthouse_pivot.position = Vector3(205, 16.9, 52)
	add_child(_lighthouse_pivot)
	var beam := SpotLight3D.new()
	beam.light_color = Color(1.0, 0.92, 0.7)
	beam.light_energy = 5.0
	beam.spot_range = 90.0
	beam.spot_angle = 12.0
	beam.shadow_enabled = false
	beam.rotation_degrees = Vector3(-6, 0, 0)
	_lighthouse_pivot.add_child(beam)
	# Landing dock marker.
	_box(Vector3(183, 0.1, 40), Vector3(4.5, 0.2, 6.5), Color(0.34, 0.27, 0.18))
	_box(Vector3(181.5, 1.0, 40), Vector3(0.2, 2.0, 0.2), Color(0.3, 0.32, 0.34))
	if AssetLibrary != null and AssetLibrary.real_available:
		_spawn_model("lantern", Vector3(181.5, 2.0, 40), 0.0, 1.2, Vector3.INF, Vector3.ZERO, Color(1.0, 0.85, 0.4))
	else:
		_box(Vector3(181.5, 2.1, 40), Vector3(0.5, 0.4, 0.5), Color(1.0, 0.85, 0.4), false, 2.0)
	_lamp(Vector3(181.5, 2.3, 40), Color(1.0, 0.85, 0.4), 1.2, 9.0, "lighthouse", Vector3.ZERO, false)
	_spawn_model("rock_cluster", Vector3(200.5, 0.0, 50.0), 1.2, 1.3, Vector3.INF, Vector3.ZERO, Color(0.22, 0.22, 0.24), 80.0)


# ===========================================================================
# Spawning: boat, players, guards
# ===========================================================================

func _spawn_boat() -> void:
	boat = EscapeBoat.new()
	boat.name = "EscapeBoat"
	add_child(boat)
	boat.global_position = DOCK_POS
	boat.rotation.y = -PI / 2.0
	boat.set_multiplayer_authority(1)
	var area := _make_interactable(
		Vector3(DOCK_POS.x - 1.0, 0.7, DOCK_POS.z), Vector3(4.0, 2.6, 6.4),
		"boat", "فحص القارب", "boat",
		func(player): _on_boat_interact(player),
		Callable(),
		func(player): return _boat_prompt(player)
	)
	area.name = "BoatInteract"
	area.reparent(boat, false)
	area.position = Vector3(-1.0, 1.0, 0.0)


func _boat_prompt(player: Node) -> String:
	var p := player as GamePlayer
	if p == null:
		return ""
	if p.inventory.held_item != "" and boat.missing_items().has(p.inventory.held_item):
		return "تثبيت %s على القارب" % ItemCatalog.display_name(p.inventory.held_item)
	if boat.all_installed():
		return "اصعد القارب"
	return "فحص القارب"


func _spawn_players() -> void:
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	var local_id := NetworkManager.local_id()
	var idx := 0
	for pid in ids:
		var info: Dictionary = NetworkManager.players[pid]
		var p := GamePlayer.new()
		var is_local: bool = int(pid) == local_id
		p.setup(int(pid), String(info.get("name", "سجين")), int(pid), is_local, int(info.get("color", idx)))
		add_child(p)
		p.set_multiplayer_authority(int(pid))
		p.global_position = SPAWN_POINTS[idx % SPAWN_POINTS.size()]
		p.rotation.y = PI if idx < 2 else 0.0
		p.yaw = p.rotation.y
		players[int(pid)] = p
		if is_local:
			GameState.local_player = p
		idx += 1
	if GameState.local_player == null:
		# Fallback (should not happen): create a local player.
		var p := GamePlayer.new()
		p.setup(1, "سجين", 1, true, 0)
		add_child(p)
		p.global_position = SPAWN_POINTS[0]
		players[1] = p
		GameState.local_player = p


func _spawn_guards() -> void:
	var day_scale := Balance.guard_day_scale(_current_day)
	var specs: Array[Dictionary] = [
		{"pos": Vector3(-48, 0.2, 0), "path": [Vector3(-64, 0, 0), Vector3(-46, 0, 0)]},
		{"pos": Vector3(-32, 0.2, -12), "path": [Vector3(-32, 0, -12), Vector3(24, 0, -12), Vector3(24, 0, 8), Vector3(-10, 0, 8)]},
		{"pos": Vector3(-38, 0.2, 2), "path": [Vector3(-38, 0, 2), Vector3(26, 0, 2)]},
		{"pos": Vector3(34, 0.2, -6), "path": [Vector3(34, 0, -6), Vector3(34, 0, 14), Vector3(48, 0, 14), Vector3(48, 0, -6)]},
	]
	for i in specs.size():
		var g := Guard.new()
		var path: Array[Vector3] = []
		for wp in specs[i]["path"]:
			path.append(wp)
		g.setup(i, path, day_scale)
		add_child(g)
		g.global_position = specs[i]["pos"]
		g.set_multiplayer_authority(1)
		guards.append(g)


# ===========================================================================
# Interactables: items, documents, doors, boat
# ===========================================================================

func _make_interactable(pos: Vector3, size: Vector3, id: String, prompt_text: String, use_kind: String, cb: Callable, cond: Callable = Callable(), provider: Callable = Callable()) -> Interactable:
	var area := Interactable.new()
	area.collision_layer = 2
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	area.add_child(shape)
	add_child(area)
	area.position = pos
	area.setup(id, prompt_text, use_kind, cb, cond, provider)
	return area


func _create_info_files() -> void:
	for id in INFO_FILES:
		var def: Dictionary = INFO_FILES[id]
		var area := _make_interactable(
			def["pos"], Vector3(0.7, 0.6, 0.7), id,
			"قراءة: %s" % def["title"], "info",
			func(_player): _on_discover_interact(id, String(def["title"]))
		)
		area.name = "Info_" + id
		info_nodes[id] = area
		var paper := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.42, 0.06, 0.55)
		paper.mesh = mesh
		paper.position = def["pos"] - Vector3(0, 0.15, 0)
		paper.material_override = _mat(Color(0.92, 0.9, 0.82), 0.35)
		add_child(paper)


func _spawn_items() -> void:
	for id in item_nodes.keys():
		var n = item_nodes[id]
		if n != null and is_instance_valid(n):
			n.queue_free()
	item_nodes.clear()
	for id in ItemCatalog.REQUIRED_ITEMS:
		if bool(GameState.resources_done.get(id, false)):
			continue
		var def: Dictionary = ItemCatalog.ITEMS[id]
		var candidates: Array = def["candidates"]
		var pick := _rng.randi_range(0, candidates.size() - 1)
		_create_item_node(id, candidates[pick], false)


func _decorate_island() -> void:
	# Real CC0 trees, shrubs, ferns, grass tufts and coastal rocks.
	var trees: Array = [
		["dry_tree", Vector3(-40, 0.0, 38), 0.4, 1.4], ["dry_tree", Vector3(14, 0.0, 39), 2.1, 1.2],
		["dead_tree", Vector3(38, 0.1, -33), 0.9, 1.5], ["dead_tree", Vector3(-68, 0.1, 28), 2.4, 1.6],
		["tree_stump", Vector3(-20, 0.05, -36), 0.5, 1.3], ["tree_stump", Vector3(34, 0.05, 30), 1.8, 1.2],
		["dry_tree", Vector3(-72, 0.0, -18), 3.3, 1.5], ["dry_tree", Vector3(46, 0.0, 20), 1.0, 1.1],
	]
	for t in trees:
		_spawn_model(String(t[0]), t[1], float(t[2]), float(t[3]), Vector3.INF, Vector3.ZERO, Color(0.24, 0.2, 0.15), 75.0)
	var plants: Array = [
		["shrub", Vector3(-33, 0.0, 26), 0.2, 2.2], ["shrub", Vector3(-12, 0.0, 27), 1.1, 1.8],
		["shrub", Vector3(9, 0.0, -27), 2.0, 2.4], ["shrub", Vector3(24, 0.0, 27), 0.7, 2.1],
		["shrub", Vector3(-50, 0.0, -32), 1.4, 2.0], ["shrub", Vector3(40, 0.0, -12), 0.3, 1.9],
		["fern", Vector3(-25, 0.0, 34), 0.4, 1.8], ["fern", Vector3(18, 0.0, -36), 2.2, 2.0],
		["fern", Vector3(-66, 0.0, 38), 1.0, 1.9], ["fern", Vector3(44, 0.0, 34), 2.7, 1.7],
		["grass_tuft", Vector3(-30, 0.0, 30), 0.0, 3.2], ["grass_tuft", Vector3(-8, 0.0, 30), 1.3, 3.8],
		["grass_tuft", Vector3(16, 0.0, 30), 0.8, 3.4], ["grass_tuft", Vector3(37, 0.0, -27), 2.4, 3.6],
		["grass_tuft", Vector3(-52, 0.0, 27), 1.9, 3.3], ["grass_tuft", Vector3(-60, 0.0, -35), 0.5, 3.5],
	]
	for s in plants:
		_spawn_model(String(s[0]), s[1], float(s[2]), float(s[3]), Vector3.INF, Vector3.ZERO, Color(0.18, 0.25, 0.14), 55.0)
	var rocks: Array = [
		["rock_boulder", Vector3(48, -0.2, -30), 0.7, 1.8], ["rock_coast", Vector3(-64, -0.1, 42), 2.1, 1.6],
		["rock_boulder", Vector3(-62, -0.2, -28), 1.6, 1.5], ["rock_coast", Vector3(26, -0.2, 43), 0.4, 1.9],
		["rock_cluster", Vector3(-34, -0.4, -42), 1.2, 1.5], ["rock_boulder", Vector3(40, -0.2, 40), 2.8, 1.6],
		["rock_coast", Vector3(193, 0.0, 32), 0.6, 1.4], ["rock_boulder", Vector3(222, 0.0, 60), 1.9, 1.5],
		["rock_cluster", Vector3(190, -0.1, 63), 2.3, 1.2],
	]
	for r in rocks:
		_spawn_model(String(r[0]), r[1], float(r[2]), float(r[3]), Vector3.INF, Vector3.ZERO, Color(0.22, 0.22, 0.24), 80.0)
	# A beached old shipwreck near the lighthouse shore (decorative landmark).
	_spawn_model("boat", Vector3(166, -1.0, 64), 0.9, 0.32, Vector3.INF, Vector3.ZERO, Color(0.2, 0.17, 0.13), 110.0)


func _create_item_node(item_id: String, pos: Vector3, dropped: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Item_%s_%d" % [item_id, Time.get_ticks_msec()]
	add_child(root)
	root.position = pos
	var spec: Dictionary = ITEM_MODELS.get(item_id, {})
	var model_node: Node3D = null
	if not spec.is_empty() and AssetLibrary != null and AssetLibrary.real_available:
		model_node = AssetLibrary.instantiate_model(String(spec["id"]))
	if model_node != null:
		model_node.scale = Vector3.ONE * float(spec["scale"])
		model_node.position = Vector3(0, float(spec["y"]), 0)
		model_node.rotation.y = float(spec["rot"])
		root.add_child(model_node)
		_models_used[String(spec["id"])] = int(_models_used.get(String(spec["id"]), 0)) + 1
	else:
		var mi := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.42, 0.42, 0.42)
		mi.mesh = mesh
		mi.material_override = _mat(ItemCatalog.color(item_id), 0.6, 0.5)
		root.add_child(mi)
	var area := Interactable.new()
	area.collision_layer = 2
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.9, 1.0, 0.9)
	shape.shape = box
	area.add_child(shape)
	root.add_child(area)
	area.setup(item_id, "التقاط: %s" % ItemCatalog.display_name(item_id), "item",
		func(player): _on_item_interact(item_id, player, root, dropped))
	if not dropped:
		item_nodes[item_id] = root
	return root


func _on_item_interact(item_id: String, player: GamePlayer, node: Node3D, dropped: bool) -> void:
	if player == null or player.inventory.held_item != "":
		GameState.notify("يداك مشغولتان. أسقط العنصر الحالي أولاً.")
		return
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_pickup", player.player_id, item_id, dropped)
	elif NetworkManager.is_host():
		_host_pickup(player.player_id, item_id, dropped)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_pickup(pid: int, item_id: String, dropped: bool) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != pid:
		return
	_host_pickup(pid, item_id, dropped)


func _host_pickup(pid: int, item_id: String, dropped: bool) -> void:
	if not dropped and bool(GameState.resources_done.get(item_id, false)):
		return
	if not dropped:
		GameState.resources_done[item_id] = true
		SaveSystem.save_campaign(GameState.persistent_snapshot())
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_apply_pickup(item_id, pid)
	else:
		rpc("_rpc_apply_pickup", item_id, pid)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_pickup(item_id: String, pid: int) -> void:
	_apply_pickup(item_id, pid)


func _apply_pickup(item_id: String, pid: int) -> void:
	# Remove the pickup node (prefer the registered one, otherwise any dropped node).
	var target: Node3D = null
	if item_nodes.has(item_id) and is_instance_valid(item_nodes[item_id]):
		target = item_nodes[item_id]
		item_nodes.erase(item_id)
	else:
		for c in get_children():
			if c is Node3D and c.name.begins_with("Item_%s_" % item_id):
				target = c
				break
	var player: GamePlayer = get_player_by_id(pid)
	if target != null and is_instance_valid(target):
		target.queue_free()
	if player != null and player.is_local:
		player.pickup_item(item_id)


func on_use_item(player: GamePlayer, item_id: String) -> void:
	if boat != null and player.global_position.distance_to(boat.global_position) < 7.0:
		_install_on_boat(player, item_id)
		return
	var def: Dictionary = ItemCatalog.ITEMS.get(item_id, {})
	GameState.notify("%s: %s" % [ItemCatalog.display_name(item_id), String(def.get("description", ""))])


func _on_boat_interact(player: GamePlayer) -> void:
	if boat == null:
		return
	if player.inventory.held_item != "" and boat.missing_items().has(player.inventory.held_item):
		_install_on_boat(player, player.inventory.held_item)
		return
	if not bool(GameState.discoveries.get("found_boat", false)):
		_discover("found_boat", "قارب النجاة RHIB في الميناء")
	if boat.all_installed():
		boat.request_board(player)
		return
	var missing_names: Array[String] = []
	for id in boat.missing_items():
		missing_names.append(ItemCatalog.display_name(id))
	GameState.notify("القارب يحتاج: %s" % "، ".join(missing_names))


func _install_on_boat(player: GamePlayer, item_id: String) -> void:
	if player == null or not boat.missing_items().has(item_id):
		return
	if player.inventory.held_item != item_id:
		GameState.notify("أنت لا تحمل: %s" % ItemCatalog.display_name(item_id))
		return
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_install", player.player_id, item_id)
	elif NetworkManager.is_host():
		_host_install(player.player_id, item_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_install(pid: int, item_id: String) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != pid:
		return
	_host_install(pid, item_id)


func _host_install(pid: int, item_id: String) -> void:
	var player: GamePlayer = get_player_by_id(pid)
	if player == null or player.inventory.held_item != item_id:
		return
	if not boat.install_item(item_id):
		return
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_apply_install(item_id, pid)
	else:
		rpc("_rpc_apply_install", item_id, pid)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_install(item_id: String, pid: int) -> void:
	_apply_install(item_id, pid)


func _apply_install(item_id: String, pid: int) -> void:
	var player: GamePlayer = get_player_by_id(pid)
	if player != null and player.is_local:
		player.inventory.drop()
		player._update_hand_mesh()
		player.inventory_changed.emit()
	AudioManager.play("door")
	if pid == NetworkManager.local_id():
		GameState.notify("ثُبّت %s على القارب." % ItemCatalog.display_name(item_id))


func _on_door_interact(door_id: String, _player: GamePlayer) -> void:
	if not doors.has(door_id):
		return
	var new_open := not bool(doors[door_id]["open"])
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_door", door_id, new_open)
	elif NetworkManager.is_host():
		if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
			_apply_door(door_id, new_open)
		else:
			rpc("_rpc_apply_door", door_id, new_open)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_door(door_id: String, open: bool) -> void:
	if multiplayer.is_server():
		rpc("_rpc_apply_door", door_id, open)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_door(door_id: String, open: bool) -> void:
	_apply_door(door_id, open)


func _apply_door(door_id: String, open: bool) -> void:
	if not doors.has(door_id):
		return
	var d: Dictionary = doors[door_id]
	if bool(d["open"]) == open:
		return
	d["open"] = open
	var body: StaticBody3D = d["body"]
	var base: Vector3 = d["base_pos"]
	var target := base + Vector3(0, 2.55, 0) if open else base
	var tween := create_tween()
	tween.tween_property(body, "position", target, 0.6)
	AudioManager.play("door")


func _on_discover_interact(info_id: String, _title: String) -> void:
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_discover", info_id)
	elif NetworkManager.is_host():
		_host_discover(info_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_discover(info_id: String) -> void:
	if multiplayer.is_server():
		_host_discover(info_id)


func _host_discover(info_id: String) -> void:
	if not INFO_FILES.has(info_id):
		return
	if bool(GameState.discoveries.get(info_id, false)):
		return
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_apply_discover(info_id)
	else:
		rpc("_rpc_apply_discover", info_id)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_discover(info_id: String) -> void:
	_apply_discover(info_id)


func _apply_discover(info_id: String) -> void:
	if bool(GameState.discoveries.get(info_id, false)):
		return
	GameState.discoveries[info_id] = true
	SaveSystem.save_campaign(GameState.persistent_snapshot())
	AudioManager.play("pickup")
	if INFO_FILES.has(info_id):
		GameState.notify("اكتشفت: %s" % String(INFO_FILES[info_id]["title"]))


func _discover(id: String, title: String) -> void:
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_discover", id)
	elif NetworkManager.is_host():
		_host_discover_generic(id, title)


func _host_discover_generic(id: String, title: String) -> void:
	if bool(GameState.discoveries.get(id, false)):
		return
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_apply_discover_generic(id, title)
	else:
		rpc("_rpc_apply_discover_generic", id, title)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_discover_generic(id: String, title: String) -> void:
	_apply_discover_generic(id, title)


func _apply_discover_generic(id: String, title: String) -> void:
	if bool(GameState.discoveries.get(id, false)):
		return
	GameState.discoveries[id] = true
	SaveSystem.save_campaign(GameState.persistent_snapshot())
	GameState.notify("اكتشفت: %s" % title)


# ===========================================================================
# Gameplay callbacks
# ===========================================================================

func get_player_by_id(pid: int) -> GamePlayer:
	if players.has(pid):
		var p = players[pid]
		if p != null and is_instance_valid(p):
			return p
	return null


func emit_noise(pos: Vector3, radius: float, source: GamePlayer) -> void:
	if radius <= 2.0 and (source == null or source.crouching):
		return
	if NetworkManager.is_host():
		for g in guards:
			if g != null and is_instance_valid(g):
				g.hear_noise(pos, radius)
	elif NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_noise", pos, radius)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_noise(pos: Vector3, radius: float) -> void:
	if not multiplayer.is_server():
		return
	for g in guards:
		if g != null and is_instance_valid(g):
			g.hear_noise(pos, radius)


func on_player_caught(player: GamePlayer, _guard: Guard) -> void:
	if not NetworkManager.is_host():
		return
	if player == null or player.downed:
		return
	player.set_downed_rpc("أمسك بك أحد الحراس")
	if vfx != null:
		vfx.emit_burst("smoke", player.global_position + Vector3(0, 1.0, 0))
	_check_team_down()


func on_player_bleedout(player: GamePlayer) -> void:
	if not NetworkManager.is_host():
		return
	if player == null:
		return
	# A teammate still standing gets a last-second save; otherwise the day fails.
	var alive_other := false
	for pid in players:
		var p: GamePlayer = players[pid]
		if p != null and p != player and not p.downed:
			alive_other = true
			break
	if alive_other:
		player.global_position = SPAWN_POINTS[0]
		player._target_pos = SPAWN_POINTS[0]
		player.rpc("_rpc_revived")
		GameState.notify("%s أُنقذ في اللحظة الأخيرة." % player.player_name)
	else:
		campaign.fail_day("أُسر الفريق بالكامل أو أصيب جميع أفراده.")


func _check_team_down() -> void:
	if not NetworkManager.is_host():
		return
	if not campaign.running:
		return
	var any_alive := false
	for pid in players:
		var p: GamePlayer = players[pid]
		if p != null and is_instance_valid(p) and not p.downed:
			any_alive = true
			break
	if not any_alive:
		campaign.fail_day("أُسر الفريق بالكامل.")


func spawn_dropped_item(item_id: String, pos: Vector3) -> void:
	pos.y = maxf(0.45, pos.y - 0.6)
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_drop_spawn", item_id, pos)
	elif NetworkManager.is_host():
		_host_spawn_dropped(item_id, pos)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_drop_spawn(item_id: String, pos: Vector3) -> void:
	if multiplayer.is_server():
		_host_spawn_dropped(item_id, pos)


func _host_spawn_dropped(item_id: String, pos: Vector3) -> void:
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_create_item_node(item_id, pos, true)
	else:
		rpc("_rpc_spawn_dropped", item_id, pos)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_dropped(item_id: String, pos: Vector3) -> void:
	_create_item_node(item_id, pos, true)


func on_boat_reached_landing() -> void:
	if not NetworkManager.is_host():
		return
	if _current_day == 7 and campaign.running:
		AudioManager.play("win")
		GameState.notify("وصلتم إلى البر قرب المنارة! نجح الهروب.")
		campaign.complete_day()


func on_boat_sunk() -> void:
	if not NetworkManager.is_host():
		return
	if _current_day == 7 and campaign.running:
		campaign.fail_day("غرق القارب قبل الوصول إلى المنارة.")


func get_boat_exit_position(from: Vector3) -> Vector3:
	if from.distance_to(DOCK_POS) < 16.0:
		return Vector3(54.5, 0.3, 0.0)
	if from.distance_to(LANDING_DOCK) < 20.0:
		return LANDING_DOCK
	# Generic exit on the nearest side (kept above water when possible).
	var side := from + Vector3(0, 0, 2.6)
	side.y = maxf(side.y, 0.3)
	return side


func spawn_footstep_fx(pos: Vector3, running: bool) -> void:
	if vfx != null and (running or _current_day == 7):
		vfx.emit_burst("dust", pos + Vector3(0, 0.08, 0))


func leave_to_menu() -> void:
	_cleanup()
	NetworkManager.leave_game()
	get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


func _cleanup() -> void:
	_ended = true
	EventDirector.stop()
	AudioManager.stop_ambience()
	GameState.game_world = null
	GameState.session_active = false
	GameState.local_player = null
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_server_closed() -> void:
	_cleanup()
	# Headless test scenes manage their own lifetime when the host closes the room.
	var current := get_tree().current_scene
	if current != null and String(current.scene_file_path).contains("tests/"):
		return
	get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


# ===========================================================================
# Objectives, alarm, events
# ===========================================================================

func _info_count() -> int:
	var c := 0
	for k in GameState.discoveries:
		if String(k).begins_with("info_") and bool(GameState.discoveries[k]):
			c += 1
	return c


func _resource_count() -> int:
	var c := 0
	for id in ItemCatalog.REQUIRED_ITEMS:
		if bool(GameState.resources_done.get(id, false)):
			c += 1
	return c


func _installed_count() -> int:
	if boat == null:
		return 0
	var c := 0
	for id in boat.installed:
		if bool(boat.installed[id]):
			c += 1
	return c


func get_objective_text() -> String:
	match _current_day:
		1:
			return "اقرأ ملفين من ملفات السجن (%d/2)" % mini(_info_count(), 2)
		2:
			return "اجمع معلومات عن الدوريات (%d/3)" % mini(_info_count(), 3)
		3:
			return "اكتشف الميناء وافحص قارب النجاة" if not bool(GameState.discoveries.get("found_boat", false)) else "اكتشفت القارب"
		4:
			return "اجمع عنصرين من عناصر الهروب (%d/2)" % mini(_resource_count(), 2)
		5:
			return "استكمل عناصر الهروب الأربعة (%d/4)" % mini(_resource_count(), 4)
		6:
			return "ثبّت ثلاثة عناصر في القارب (%d/3)" % mini(_installed_count(), 3)
		7:
			return "نفّذ الهروب ووصل إلى المنارة"
	return ""


func _objective_met() -> bool:
	match _current_day:
		1:
			return _info_count() >= 2
		2:
			return _info_count() >= 3
		3:
			return bool(GameState.discoveries.get("found_boat", false))
		4:
			return _resource_count() >= 2
		5:
			return _resource_count() >= 4
		6:
			return _installed_count() >= 3
	return false


func get_team_status_text() -> String:
	var lines: Array[String] = []
	var ids: Array = players.keys()
	ids.sort()
	for pid in ids:
		var p: GamePlayer = get_player_by_id(int(pid))
		if p == null:
			continue
		var status := "نشط"
		if p.downed:
			status = "مصاب"
		elif p.hidden:
			status = "مختبئ"
		elif p.seated_boat != null:
			status = "في القارب"
		var item_text := ""
		if p.inventory.held_item != "":
			item_text = " - يحمل %s" % ItemCatalog.display_name(p.inventory.held_item)
		lines.append("%s: %s%s" % [p.player_name, status, item_text])
	if boat != null and not boat.all_installed():
		var missing := boat.missing_items().size()
		lines.append("القارب يحتاج %d عناصر" % missing)
	return "\n".join(lines)


func build_day_report(_day_number: int) -> String:
	var lines: Array[String] = []
	lines.append("سبب الفشل: %s" % (GameState.last_fail_reason if GameState.last_fail_reason != "" else "غير محدد"))
	lines.append("هدف اليوم: %s" % get_objective_text())
	lines.append("الملفات المكتشفة: %d" % _info_count())
	lines.append("عناصر الهروب المجمّعة: %d / 4" % _resource_count())
	lines.append("العناصر المثبتة على القارب: %d / 4" % _installed_count())
	lines.append("الأيام المكتملة سابقاً: %d" % _count_completed_days())
	lines.append("أداء الفريق: %d من %d أفراد ما زالوا واقفين" % [_count_alive(), players.size()])
	return "\n".join(lines)


func build_win_report() -> String:
	var lines: Array[String] = []
	lines.append("وصل الفريق إلى البر قرب المنارة في اليوم السابع.")
	lines.append("الملفات المكتشفة: %d / 4" % _info_count())
	lines.append("عناصر الهروب المجمّعة: %d / 4" % _resource_count())
	lines.append("الأيام المكتملة: %d / 7" % _count_completed_days())
	lines.append("عدد اللاعبين: %d" % players.size())
	return "\n".join(lines)


func _count_completed_days() -> int:
	var c := 0
	for i in range(1, GameState.DAYS + 1):
		if bool(GameState.objectives_done.get("day%d" % i, false)):
			c += 1
	return c


func _count_alive() -> int:
	var c := 0
	for pid in players:
		var p: GamePlayer = get_player_by_id(int(pid))
		if p != null and not p.downed:
			c += 1
	return c


func get_visibility_modifier() -> float:
	if _fog_event:
		return 0.62
	return 1.0


func get_light_factor(pos: Vector3) -> float:
	var best := 0.5
	for entry in lamps:
		var light: Light3D = entry["light"]
		if not is_instance_valid(light) or light.light_energy < 0.2:
			continue
		var rng: float = light.omni_range if light is OmniLight3D else (light as SpotLight3D).spot_range
		var d := light.global_position.distance_to(pos)
		if d < rng:
			best = maxf(best, lerpf(1.35, 0.72, clampf(d / rng, 0.0, 1.0)))
	return best


func _process(delta: float) -> void:
	if _lighthouse_pivot != null and is_instance_valid(_lighthouse_pivot):
		_lighthouse_pivot.rotate_y(delta * 0.55)
	if _sea_mesh != null and is_instance_valid(_sea_mesh):
		_sea_mesh.position.y = -1.3 + sin(Time.get_ticks_msec() * 0.0007) * 0.045
	if campaign == null:
		return
	if not NetworkManager.is_host():
		return
	# Objective completion during days 1-6.
	if campaign.running and campaign.intro_time <= 0.0 and _current_day <= 6 and not _ended:
		if _objective_met() and not _objective_done_guard:
			_objective_done_guard = true
			campaign.complete_day()
	# Alarm level from guard states.
	_alarm_sync_timer -= delta
	if _alarm_sync_timer <= 0.0:
		_alarm_sync_timer = 0.4
		var level := 0
		for g in guards:
			if g != null and is_instance_valid(g):
				level = maxi(level, g.get_alarm_contribution())
		if _security_boost > 0.0:
			level = maxi(level, 2)
		_host_set_alarm(level)


func _host_set_alarm(level: int) -> void:
	if GameState.alarm_level != level:
		GameState.set_alarm(level)
		if NetworkManager.mode != NetworkManager.Mode.SOLO and multiplayer.multiplayer_peer != null:
			rpc("_rpc_set_alarm", level)


@rpc("authority", "call_local", "reliable")
func _rpc_set_alarm(level: int) -> void:
	GameState.set_alarm(level)
	if level >= 3:
		AudioManager.play("alarm", -6.0)
	if level >= 4:
		AudioManager.play_music("chase")
	elif campaign != null and campaign.running and campaign.intro_time <= 0.0:
		AudioManager.play_music("escape" if _current_day == 7 else "planning")


func _on_event_started(event_id: String, title: String, duration: float) -> void:
	GameState.notify("حدث: %s" % title)
	AudioManager.play("alarm", -10.0)
	match event_id:
		"storm":
			if vfx != null:
				vfx.set_weather("rain")
			AudioManager.play_ambience("rain_storm")
			AudioManager.play("thunder", -4.0)
		"fog":
			AudioManager.play_ambience("fog_drift")
		"power_outage":
			AudioManager.play("switch")
		"lockdown":
			AudioManager.play("siren", -8.0)
	match event_id:
		"power_outage":
			_set_lights_group("yard", 0.15)
			_set_lights_group("harbor", 0.15)
			_power_outage = true
		"blackout_lights":
			_set_lights_group("prison", 0.4)
		"fog", "storm":
			_set_fog(true)
		"tight_security":
			_security_boost = duration
			_apply_guard_scale()
		"lucky_window":
			for g in guards:
				if g != null and is_instance_valid(g) and g._ai_active:
					g.force_distracted(minf(duration * 0.4, 14.0))
		"search":
			if guards.size() > 0:
				var g0: Guard = guards[0]
				if g0 != null and g0._ai_active:
					g0.last_known_pos = Vector3(-59, 0, 0)
					g0._change_state(Guard.State.INVESTIGATE, 14.0)
		"patrol_change":
			for g in guards:
				if g != null and is_instance_valid(g) and g.waypoints.size() > 1:
					g.waypoints.reverse()
					g.waypoint_index = 0
		"lockdown":
			_clear_lockdown()
			var body := _box(Vector3(30, 1.5, -1.5), Vector3(0.5, 3.0, 3.0), Color(0.45, 0.35, 0.12), true, 0.0, 0.6) as StaticBody3D
			_lockdown_body = body
		"guard_shift":
			for g in guards:
				if g != null and is_instance_valid(g) and g._ai_active:
					g.state_timer = 0.0
					g.waypoint_index = (g.waypoint_index + 1) % maxi(1, g.waypoints.size())
		"false_alarm":
			_host_set_alarm(3)


func _on_event_ended(event_id: String) -> void:
	match event_id:
		"power_outage":
			_power_outage = false
			_restore_lights()
		"blackout_lights":
			_restore_lights()
		"fog", "storm":
			if not EventDirector.is_active("fog") and not EventDirector.is_active("storm"):
				_set_fog(false)
				if vfx != null:
					vfx.set_weather("clear")
				AudioManager.play_ambience("sea_waves")
		"tight_security":
			_security_boost = 0.0
			_apply_guard_scale()
		"lockdown":
			_clear_lockdown()


func _apply_guard_scale() -> void:
	for g in guards:
		if g != null and is_instance_valid(g):
			g.day_scale = Balance.guard_scale_for_day(_current_day, Balance.difficulty_from_settings(), _security_boost > 0.0)


func _set_lights_group(group: String, energy_factor: float) -> void:
	for entry in lamps:
		if String(entry["group"]) != group:
			continue
		var light: Light3D = entry["light"]
		if is_instance_valid(light):
			light.light_energy = float(entry["energy"]) * energy_factor


func _restore_lights() -> void:
	for entry in lamps:
		var light: Light3D = entry["light"]
		if is_instance_valid(light):
			light.light_energy = float(entry["energy"])


func _set_fog(active: bool) -> void:
	_fog_event = active
	if _world_env != null and _world_env.environment != null:
		_world_env.environment.fog_density = 0.045 if active else _fog_base


func _clear_lockdown() -> void:
	if _lockdown_body != null and is_instance_valid(_lockdown_body):
		_lockdown_body.queue_free()
	_lockdown_body = null
