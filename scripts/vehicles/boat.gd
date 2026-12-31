extends CharacterBody3D
class_name EscapeBoat
## RHIB escape boat: engine, fuel, heat, flooding, simple sea motion and
## cooperative roles (driver, navigator, mechanic, bailer). Host simulates.

const WATER_LEVEL: float = -0.6
const LANDING_POS: Vector3 = Vector3(182.0, 0.0, 40.0)
const LANDING_RADIUS: float = 13.0
const MAX_SPEED: float = 10.5
const SYNC_INTERVAL: float = 0.1
const ROLE_NAMES: Dictionary = {
	"driver": "السائق",
	"navigator": "الملاح",
	"mechanic": "الفني",
	"bailer": "مسؤول الإنقاذ",
	"all": "الطاقم كاملاً",
}
const ROLE_ORDER: Array[String] = ["driver", "navigator", "mechanic", "bailer"]
const SEAT_OFFSETS: Dictionary = {
	"driver": Vector3(0.0, 1.0, -0.5),
	"navigator": Vector3(0.55, 1.0, 1.5),
	"mechanic": Vector3(-0.6, 1.0, 0.9),
	"bailer": Vector3(0.6, 1.0, 0.5),
	"all": Vector3(0.0, 1.0, -0.5),
}

var installed: Dictionary = {
	"bolt_cutters": false,
	"fuel_canister": false,
	"oars_lifejackets": false,
	"boat_key": false,
}
var fuel: float = 100.0
var engine_temp: float = 22.0
var water_level: float = 0.0
var engine_on: bool = false
var speed: float = 0.0
var overheated: bool = false
var occupants: Dictionary = {}  # role -> player_id
var _remote_inputs: Dictionary = {}  # player_id -> {throttle, steer}
var _bail_cooldown: float = 0.0
var _repair_cooldown: float = 0.0
var _sync_accum: float = 0.0
var _time: float = 0.0
var _target_pos: Vector3 = Vector3.ZERO
var _target_rot_y: float = 0.0
var _last_collision_alert: float = 0.0
var _hull: MeshInstance3D
var _console: MeshInstance3D
var _beacon: OmniLight3D


func _ready() -> void:
	add_to_group("boat")
	collision_layer = 1
	collision_mask = 1
	_target_pos = global_position
	_target_rot_y = rotation.y
	_build_nodes()


func _build_nodes() -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.2, 0.9, 4.6)
	col.shape = shape
	col.position = Vector3(0, 0.45, 0)
	add_child(col)

	_hull = MeshInstance3D.new()
	var hull_mesh := BoxMesh.new()
	hull_mesh.size = Vector3(2.2, 0.8, 4.6)
	_hull.mesh = hull_mesh
	_hull.position = Vector3(0, 0.4, 0)
	var hull_mat := StandardMaterial3D.new()
	hull_mat.albedo_color = Color(0.24, 0.26, 0.29)
	hull_mat.roughness = 0.7
	_hull.material_override = hull_mat
	add_child(_hull)

	var tube := MeshInstance3D.new()
	var tube_mesh := CapsuleMesh.new()
	tube_mesh.radius = 0.28
	tube_mesh.height = 4.8
	tube.mesh = tube_mesh
	tube.rotation.x = PI * 0.5
	tube.scale = Vector3(1.15, 1.0, 0.55)
	tube.position = Vector3(0, 0.72, 0.2)
	var tube_mat := StandardMaterial3D.new()
	tube_mat.albedo_color = Color(0.85, 0.42, 0.12)
	tube.material_override = tube_mat
	add_child(tube)

	_console = MeshInstance3D.new()
	var con_mesh := BoxMesh.new()
	con_mesh.size = Vector3(0.7, 0.45, 0.5)
	_console.mesh = con_mesh
	_console.position = Vector3(0, 1.05, -0.6)
	var con_mat := StandardMaterial3D.new()
	con_mat.albedo_color = Color(0.12, 0.14, 0.16)
	_console.material_override = con_mat
	add_child(_console)

	# Engine block at the stern.
	var engine := MeshInstance3D.new()
	var engine_mesh := BoxMesh.new()
	engine_mesh.size = Vector3(0.6, 0.7, 0.6)
	engine.mesh = engine_mesh
	engine.position = Vector3(0, 1.0, 1.9)
	var engine_mat := StandardMaterial3D.new()
	engine_mat.albedo_color = Color(0.2, 0.22, 0.25)
	engine.material_override = engine_mat
	add_child(engine)

	_beacon = OmniLight3D.new()
	_beacon.position = Vector3(0, 1.8, 0)
	_beacon.light_color = Color(1.0, 0.35, 0.25)
	_beacon.light_energy = 0.0
	_beacon.omni_range = 8.0
	add_child(_beacon)

	# Real CC0 props on the RHIB: a lifebuoy and a storm lantern.
	if AssetLibrary != null and AssetLibrary.real_available:
		var buoy: Node3D = AssetLibrary.instantiate_model("lifebuoy")
		if buoy != null:
			buoy.scale = Vector3.ONE * 0.55
			buoy.position = Vector3(1.05, 0.85, 1.45)
			buoy.rotation_degrees = Vector3(0, 90, 0)
			add_child(buoy)
		var lantern_model: Node3D = AssetLibrary.instantiate_model("lantern")
		if lantern_model != null:
			lantern_model.scale = Vector3.ONE * 0.85
			lantern_model.position = Vector3(0, 1.05, -1.65)
			add_child(lantern_model)

	# A subtle navigation light so teammates find the boat at night.
	var nav := OmniLight3D.new()
	nav.position = Vector3(0, 1.4, -1.2)
	nav.light_color = Color(0.45, 0.75, 1.0)
	nav.light_energy = 0.8
	nav.omni_range = 7.0
	add_child(nav)


# ---------------------------------------------------------------------------
# Requirements
# ---------------------------------------------------------------------------

func all_installed() -> bool:
	for id in installed:
		if not bool(installed[id]):
			return false
	return true


func missing_items() -> Array[String]:
	var out: Array[String] = []
	for id in ItemCatalog.REQUIRED_ITEMS:
		if not bool(installed.get(id, false)):
			out.append(id)
	return out


func install_item(item_id: String) -> bool:
	if not installed.has(item_id) or bool(installed[item_id]):
		return false
	installed[item_id] = true
	return true


func can_launch() -> bool:
	return all_installed() and fuel > 0.0


# ---------------------------------------------------------------------------
# Boarding and roles
# ---------------------------------------------------------------------------

func request_board(player: GamePlayer) -> void:
	if player == null or player.downed:
		return
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_board", player.player_id)
	else:
		_host_assign_board(player.player_id)


func request_leave(player: GamePlayer) -> void:
	if player == null:
		return
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_leave", player.player_id)
	else:
		_host_remove_board(player.player_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_board(pid: int) -> void:
	if not multiplayer.is_server():
		return
	_host_assign_board(pid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_leave(pid: int) -> void:
	if not multiplayer.is_server():
		return
	_host_remove_board(pid)


func _host_assign_board(pid: int) -> void:
	var world := GameState.game_world
	if world == null:
		return
	var player: GamePlayer = world.get_player_by_id(pid)
	if player == null or player.downed:
		return
	for role in occupants:
		if int(occupants[role]) == pid:
			return
	var chosen := ""
	var solo := NetworkManager.player_count() <= 1
	if solo:
		chosen = "all"
	else:
		for role in ROLE_ORDER:
			if not occupants.has(role):
				chosen = role
				break
	if chosen == "":
		GameState.notify("القارب ممتلئ.")
		return
	occupants[chosen] = pid
	_dispatch_board(pid, chosen, true)


func _host_remove_board(pid: int) -> void:
	for role in occupants.keys():
		if int(occupants[role]) == pid:
			occupants.erase(role)
			_dispatch_board(pid, role, false)
			return


func _dispatch_board(pid: int, role: String, boarded: bool) -> void:
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_rpc_apply_board(pid, role, boarded)
	else:
		rpc("_rpc_apply_board", pid, role, boarded)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_board(pid: int, role: String, boarded: bool) -> void:
	var world := GameState.game_world
	if world == null:
		return
	var player: GamePlayer = world.get_player_by_id(pid)
	if player == null:
		return
	if boarded:
		player.seated_boat = self
		player.boat_role = role
		player.crouching = false
		player.global_position = get_seat_position(role)
		if player.is_local:
			GameState.notify("أنت الآن: %s. استخدم أزرار القارب." % ROLE_NAMES.get(role, role))
	else:
		player.seated_boat = null
		player.boat_role = ""
		if GameState.game_world != null and GameState.game_world.has_method("get_boat_exit_position"):
			player.global_position = GameState.game_world.get_boat_exit_position(global_position)
		player._target_pos = player.global_position


func remove_player(player: GamePlayer) -> void:
	_host_remove_board(player.player_id)


func get_seat_position(role: String) -> Vector3:
	var offset: Vector3 = SEAT_OFFSETS.get(role, SEAT_OFFSETS["driver"])
	return global_transform * offset


func get_occupant_player(role: String) -> GamePlayer:
	if not occupants.has(role):
		return null
	if GameState.game_world == null:
		return null
	return GameState.game_world.get_player_by_id(int(occupants[role]))


func local_role() -> String:
	var p := GameState.local_player as GamePlayer
	if p == null or p.seated_boat != self:
		return ""
	return p.boat_role


# ---------------------------------------------------------------------------
# Client input -> host
# ---------------------------------------------------------------------------

func send_local_input(throttle: float, steer: float) -> void:
	var p := GameState.local_player as GamePlayer
	if p == null:
		return
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_boat_input", p.player_id, throttle, steer)
	else:
		_remote_inputs[p.player_id] = {"throttle": throttle, "steer": steer}


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_boat_input(pid: int, throttle: float, steer: float) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != pid:
		return
	_remote_inputs[pid] = {"throttle": clampf(throttle, 0.0, 1.0), "steer": clampf(steer, -1.0, 1.0)}


func request_bail() -> void:
	var p := GameState.local_player as GamePlayer
	if p == null or p.seated_boat != self:
		return
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_bail", p.player_id)
	else:
		_host_bail(p.player_id)


func request_repair() -> void:
	var p := GameState.local_player as GamePlayer
	if p == null or p.seated_boat != self:
		return
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_repair", p.player_id)
	else:
		_host_repair(p.player_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_bail(pid: int) -> void:
	if multiplayer.is_server():
		_host_bail(pid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_repair(pid: int) -> void:
	if multiplayer.is_server():
		_host_repair(pid)


func _role_allows(pid: int, roles: Array) -> bool:
	for role in occupants:
		if int(occupants[role]) == pid:
			return roles.has(String(role)) or String(role) == "all"
	return false


func _host_bail(pid: int) -> void:
	if _bail_cooldown > 0.0 or not _role_allows(pid, ["bailer", "driver", "navigator", "mechanic"]):
		return
	_bail_cooldown = 0.7
	water_level = maxf(0.0, water_level - 14.0)
	AudioManager.play("water")


func _host_repair(pid: int) -> void:
	if _repair_cooldown > 0.0 or not _role_allows(pid, ["mechanic", "driver"]):
		return
	_repair_cooldown = 2.0
	engine_temp = maxf(22.0, engine_temp - 32.0)
	if engine_temp < 80.0:
		overheated = false
	AudioManager.play("interact")
	if GameState.local_player != null and GameState.local_player.player_id == pid:
		GameState.notify("أصلحت المحرك.")


# ---------------------------------------------------------------------------
# Simulation (host) / interpolation (clients)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_time += delta
	_bail_cooldown = maxf(0.0, _bail_cooldown - delta)
	_repair_cooldown = maxf(0.0, _repair_cooldown - delta)
	if NetworkManager.is_host():
		_collect_host_local_input()
		_simulate(delta)
		if NetworkManager.mode != NetworkManager.Mode.SOLO and multiplayer.multiplayer_peer != null:
			_sync_accum += delta
			if _sync_accum >= SYNC_INTERVAL:
				_sync_accum = 0.0
				rpc("_rpc_boat_sync", global_position, rotation.y, engine_on, fuel, engine_temp, water_level, speed)
	else:
		global_position = global_position.lerp(_target_pos, clampf(delta * 8.0, 0.0, 1.0))
		rotation.y = lerp_angle(rotation.y, _target_rot_y, clampf(delta * 8.0, 0.0, 1.0))


func _collect_host_local_input() -> void:
	var p := GameState.local_player as GamePlayer
	if p == null:
		return
	if p.seated_boat != self:
		return
	if not (_role_allows(p.player_id, ["driver", "navigator", "bailer", "mechanic"])):
		return
	var throttle := 0.0
	var steer := 0.0
	if Input.is_action_pressed("move_forward"):
		throttle = 1.0
	if Input.is_action_pressed("move_left"):
		steer = -1.0
	elif Input.is_action_pressed("move_right"):
		steer = 1.0
	if absf(p.boat_throttle_input) > 0.01:
		throttle = clampf(p.boat_throttle_input, 0.0, 1.0)
	if absf(p.boat_steer_input) > 0.01:
		steer = clampf(p.boat_steer_input, -1.0, 1.0)
	_remote_inputs[p.player_id] = {"throttle": throttle, "steer": steer}


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_boat_sync(pos: Vector3, rot_y: float, on: bool, new_fuel: float, new_temp: float, new_water: float, new_speed: float) -> void:
	_target_pos = pos
	_target_rot_y = rot_y
	engine_on = on
	fuel = new_fuel
	engine_temp = new_temp
	water_level = new_water
	speed = new_speed


func _simulate(delta: float) -> void:
	var storm := EventDirector.is_active("storm")
	var driver_pid := -1
	if occupants.has("all"):
		driver_pid = int(occupants["all"])
	elif occupants.has("driver"):
		driver_pid = int(occupants["driver"])
	var throttle := 0.0
	var steer := 0.0
	if driver_pid > 0 and _remote_inputs.has(driver_pid):
		throttle = float(_remote_inputs[driver_pid].get("throttle", 0.0))
		steer = float(_remote_inputs[driver_pid].get("steer", 0.0))

	var ready_to_run := all_installed() and fuel > 0.0 and water_level < 100.0
	if engine_temp >= 105.0:
		overheated = true
	if overheated:
		throttle = 0.0
		if engine_temp < 78.0:
			overheated = false
	engine_on = ready_to_run and throttle > 0.05

	if engine_on:
		fuel = maxf(0.0, fuel - throttle * 0.32 * delta)
		engine_temp = clampf(engine_temp + (throttle * 2.4 - 0.85) * delta, 20.0, 125.0)
		var leak_rate := 0.42 + (0.85 if storm else 0.0)
		water_level = minf(100.0, water_level + leak_rate * delta)
	else:
		engine_temp = clampf(engine_temp - 1.4 * delta, 20.0, 125.0)
		water_level = minf(100.0, water_level + 0.14 * delta)

	var target_speed := MAX_SPEED * throttle if (ready_to_run and not overheated) else 0.0
	speed = move_toward(speed, target_speed, 3.2 * delta)

	# Small extra drag from flooding.
	if water_level > 60.0:
		speed *= (1.0 - 0.004 * (water_level - 60.0))

	rotation.y -= steer * 1.25 * delta * clampf(speed / 4.0, 0.0, 1.0)
	var forward := -transform.basis.z
	velocity.x = forward.x * speed
	velocity.z = forward.z * speed
	velocity.y = 0.0
	move_and_slide()

	# Waves: vertical bob that grows during a storm.
	var wave_amp := 0.14 + (0.38 if storm else 0.0) + 0.0015 * water_level
	var base_y := 0.0 if global_position.x < 55.0 else WATER_LEVEL
	global_position.y = base_y + sin(_time * 1.35) * wave_amp + 0.08 * speed * 0.0

	# Collision with rocks or land leaks water and kills speed.
	if get_slide_collision_count() > 0 and speed > 1.5:
		_last_collision_alert -= delta
		speed *= 0.86
		water_level = minf(100.0, water_level + 3.0)
		if _last_collision_alert <= 0.0:
			_last_collision_alert = 2.0
			AudioManager.play("hit")
			GameState.notify("اصطدام! تسربت مياه إلى القارب.")

	_beacon.light_energy = 1.6 if water_level > 55.0 or water_level > 85.0 else 0.0

	if water_level >= 100.0 and GameState.game_world != null:
		GameState.game_world.on_boat_sunk()
		water_level = 0.0
		speed = 0.0

	if GameState.game_world != null:
		var dx := global_position.x - LANDING_POS.x
		var dz := global_position.z - LANDING_POS.z
		if Vector2(dx, dz).length() <= LANDING_RADIUS and speed > 0.5:
			GameState.game_world.on_boat_reached_landing()


# ---------------------------------------------------------------------------
# HUD helpers
# ---------------------------------------------------------------------------

func engine_temperature_text() -> String:
	if overheated:
		return "المحرك ساخن جداً! أصلحه"
	return "حرارة المحرك: %d°" % int(engine_temp)


func fuel_text() -> String:
	return "الوقود: %d٪" % int(fuel)


func water_text() -> String:
	return "المياه داخل القارب: %d٪" % int(water_level)


func speed_text() -> String:
	return "%d كم/س" % int(speed * 3.6)


func reset_for_retry() -> void:
	occupants.clear()
	_remote_inputs.clear()
	fuel = 100.0
	engine_temp = 22.0
	water_level = 0.0
	engine_on = false
	speed = 0.0
	overheated = false
	# Installed items stay installed: they are persistent campaign resources.
