extends CharacterBody3D
class_name GamePlayer
## First-person player with touch + keyboard controls, inventory, noise,
## downed/revive state and LAN state sync (each peer owns its own player).

signal inventory_changed
signal downed_changed
signal prompt_changed(prompt: String)

const WALK_SPEED := 4.2
const SPRINT_SPEED := 6.6
const CROUCH_SPEED := 2.2
const JUMP_VELOCITY := 4.6
const MOUSE_SENS := 0.0025
const GRAVITY := 15.0
const DOWNED_TIME := 45.0
const SYNC_INTERVAL := 0.05

var player_id: int = 1
var owner_peer_id: int = 1
var player_name: String = "سجين"
var color_index: int = 0
var is_local: bool = false

var downed: bool = false
var downed_timer: float = 0.0
var crouching: bool = false
var sprinting: bool = false
var hidden: bool = false
var seated_boat: Node = null
var boat_role: String = ""
var boat_throttle_input: float = 0.0
var boat_steer_input: float = 0.0

var inventory := Inventory.new()
var stamina := Stamina.new()
var yaw: float = 0.0
var pitch: float = 0.0

# Touch input, filled by the HUD touch controls.
var touch_move: Vector2 = Vector2.ZERO
var touch_look: Vector2 = Vector2.ZERO

var _target_pos: Vector3 = Vector3.ZERO
var _target_yaw: float = 0.0
var _target_pitch: float = 0.0
var _sync_accum: float = 0.0
var _noise_accum: float = 0.0
var _revive_time: float = 0.0
var _revive_target: Node = null
var _current_prompt: String = ""
var _current_target: Node = null
var _gravity_accum: float = 0.0
var _step_accum: float = 0.0
var _bob_time: float = 0.0

var head: Node3D
var camera: Camera3D
var ray: RayCast3D
var body_mesh: Node3D
var flashlight: SpotLight3D
var hand_item_mesh: MeshInstance3D
var _char_anim: AnimationPlayer = null
var _char_anim_name: String = ""
var _last_anim_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	add_to_group("players")
	collision_layer = 1
	collision_mask = 1
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.3
	_build_nodes()
	_target_pos = global_position


func _build_nodes() -> void:
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.7
	col.shape = shape
	col.position = Vector3(0, 0.85, 0)
	add_child(col)

	body_mesh = _build_character_model()

	head = Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, 1.58, 0)
	add_child(head)

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 75.0
	camera.near = 0.08
	camera.far = 320.0
	camera.current = is_local
	head.add_child(camera)

	ray = RayCast3D.new()
	ray.name = "InteractRay"
	ray.target_position = Vector3(0, 0, -2.7)
	ray.collision_mask = 2
	ray.collide_with_areas = true
	ray.collide_with_bodies = false
	ray.enabled = true
	camera.add_child(ray)

	# Small dim flashlight so the player can read the environment at night.
	flashlight = SpotLight3D.new()
	flashlight.position = Vector3(0.15, -0.1, 0)
	flashlight.light_color = Color(1.0, 0.95, 0.82)
	flashlight.light_energy = 1.4
	flashlight.spot_range = 14.0
	flashlight.spot_angle = 32.0
	flashlight.shadow_enabled = false
	flashlight.visible = is_local
	camera.add_child(flashlight)

	hand_item_mesh = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.22, 0.22, 0.22)
	hand_item_mesh.mesh = box
	hand_item_mesh.position = Vector3(0.3, -0.25, -0.5)
	hand_item_mesh.visible = false
	camera.add_child(hand_item_mesh)


## Real CC0 KayKit character (Rogue) with idle/walk/run animations and a
## player-color tint; falls back to the old capsule when the pack is absent.
func _build_character_model() -> Node3D:
	var tint: Color = NetworkManager.PLAYER_COLORS[color_index % NetworkManager.PLAYER_COLORS.size()]
	if AssetLibrary != null and AssetLibrary.real_available:
		var ch: Node3D = AssetLibrary.instantiate_character("player", 1.74, tint.lightened(0.25))
		if ch != null:
			add_child(ch)
			_char_anim = ch.get_meta("animation_player", null) as AnimationPlayer
			if _char_anim != null:
				_char_anim.play("Idle")
				_char_anim_name = "Idle"
			return ch
	var fallback := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.33
	capsule.height = 1.65
	fallback.mesh = capsule
	fallback.position = Vector3(0, 0.85, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.85
	fallback.material_override = mat
	add_child(fallback)
	return fallback


func _update_character_animation() -> void:
	if _char_anim == null:
		return
	var target := "Idle"
	var moved := global_position.distance_to(_last_anim_pos) > 0.01
	_last_anim_pos = global_position
	var speed := Vector2(velocity.x, velocity.z).length()
	if downed:
		target = "Lie_Idle"
	elif moved or speed > 0.3:
		if sprinting or speed > 5.0:
			target = "Running_A"
		elif crouching:
			target = "Walking_C" if _char_anim.has_animation("Walking_C") else "Walking_A"
		else:
			target = "Walking_A"
	if target != _char_anim_name and _char_anim.has_animation(target):
		_char_anim.play(target, 0.15)
		_char_anim_name = target


func setup(id: int, pname: String, p_owner: int, local: bool, p_color: int) -> void:
	player_id = id
	player_name = pname
	owner_peer_id = p_owner
	is_local = local
	color_index = p_color
	name = "Player_%d" % id


# ---------------------------------------------------------------------------
# Input (local player only)
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_local or seated_boat != null:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(-event.relative * MOUSE_SENS * float(SaveSystem.settings.get("camera_sensitivity", 1.0)))
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _look(delta: Vector2) -> void:
	var sens := float(SaveSystem.settings.get("camera_sensitivity", 1.0))
	yaw -= delta.x * sens
	var inv := -1.0 if bool(SaveSystem.settings.get("invert_y", false)) else 1.0
	pitch = clampf(pitch - delta.y * sens * inv, deg_to_rad(-80.0), deg_to_rad(80.0))


func apply_touch_look(delta_px: Vector2) -> void:
	if not is_local:
		return
	var sens := 0.0035 * float(SaveSystem.settings.get("camera_sensitivity", 1.0))
	var inv := -1.0 if bool(SaveSystem.settings.get("invert_y", false)) else 1.0
	yaw -= delta_px.x * sens
	pitch = clampf(pitch - delta_px.y * sens * inv, deg_to_rad(-80.0), deg_to_rad(80.0))


# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if is_local:
		rotation.y = yaw
		head.rotation.x = pitch
		if seated_boat != null and is_instance_valid(seated_boat):
			global_position = seated_boat.get_seat_position(boat_role)
		if downed:
			downed_timer -= delta
			if downed_timer <= 0.0 and _can_fail_on_bleedout():
				GameState.game_world.on_player_bleedout(self)
		# Small head bob while walking or sprinting for a more physical camera.
		var bob_target := 0.0
		if is_on_floor() and Vector2(velocity.x, velocity.z).length() > 0.6 and not downed and seated_boat == null:
			_bob_time += delta * (10.0 if sprinting else 7.0)
			bob_target = sin(_bob_time) * (0.045 if sprinting else 0.028)
		camera.position.y = lerp(camera.position.y, bob_target, clampf(delta * 10.0, 0.0, 1.0))
		if _revive_target != null and is_instance_valid(_revive_target):
			_revive_time += delta
			if _revive_time >= 3.0:
				_revive_target.rpc("_rpc_revived")
				_revive_target = null
				_revive_time = 0.0
		_update_prompt()
		if NetworkManager.mode != NetworkManager.Mode.SOLO and multiplayer.multiplayer_peer != null:
			_sync_accum += delta
			if _sync_accum >= SYNC_INTERVAL:
				_sync_accum = 0.0
				rpc("_rpc_sync", global_position, yaw, pitch, _pack_flags(), inventory.held_item)
	else:
		# Remote side: interpolate to the last received state.
		global_position = global_position.lerp(_target_pos, clampf(delta * 14.0, 0.0, 1.0))
		yaw = lerp_angle(yaw, _target_yaw, clampf(delta * 14.0, 0.0, 1.0))
		pitch = lerp_angle(pitch, _target_pitch, clampf(delta * 14.0, 0.0, 1.0))
		rotation.y = yaw
		head.rotation.x = pitch
	_update_character_animation()


func _physics_process(delta: float) -> void:
	if not is_local or seated_boat != null:
		return
	if downed or GameState.game_world == null or not GameState.game_world.accepts_player_input():
		velocity.x = 0
		velocity.z = 0
		stamina.tick(delta, false)
		_apply_gravity(delta)
		move_and_slide()
		return
	var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if touch_move.length() > 0.12:
		input_vec = touch_move
	if input_vec.length() > 1.0:
		input_vec = input_vec.normalized()

	if Input.is_action_just_pressed("jump"):
		jump()
	if Input.is_action_just_pressed("interact"):
		try_interact()
	if Input.is_action_just_pressed("drop_item"):
		drop_item()
	if Input.is_action_just_pressed("use_item"):
		use_item()
	if Input.is_action_just_pressed("crouch"):
		toggle_crouch()
	if Input.is_action_just_pressed("sprint"):
		toggle_sprint()

	# Stamina: sprinting drains the reserve; heavy items drain it faster.
	var has_input := input_vec.length() > 0.15
	var can_run := sprinting and has_input and stamina.can_sprint()
	if sprinting and has_input and not stamina.can_sprint():
		sprinting = false
	var load_factor := 1.0
	if inventory.held_item != "":
		load_factor = 1.0 + 0.08 * float(ItemCatalog.weight(inventory.held_item))
	stamina.tick(delta, can_run, load_factor)

	var speed := WALK_SPEED
	if crouching:
		speed = CROUCH_SPEED
	elif can_run:
		speed = SPRINT_SPEED
	speed *= inventory.speed_multiplier()

	var dir := (transform.basis * Vector3(input_vec.x, 0, input_vec.y)).normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_apply_gravity(delta)
	move_and_slide()

	# Emit noise, footsteps and dust while moving.
	var moving := dir.length() > 0.1 and is_on_floor()
	if moving:
		_noise_accum += delta
		if _noise_accum >= 0.45:
			_noise_accum = 0.0
			var radius := Vision.noise_radius_for_activity(can_run, crouching)
			GameState.game_world.emit_noise(global_position, radius, self)
		_step_accum += delta * (1.7 if can_run else (0.75 if crouching else 1.15))
		if _step_accum >= 1.0:
			_step_accum = 0.0
			AudioManager.play("footstep", -6.0 if can_run else -11.0)
			if GameState.game_world.has_method("spawn_footstep_fx"):
				GameState.game_world.spawn_footstep_fx(global_position, can_run)
	else:
		_noise_accum = 0.3
		_step_accum = 0.6


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = -0.5


func _pack_flags() -> int:
	var f := 0
	if crouching:
		f |= 1
	if sprinting:
		f |= 2
	if downed:
		f |= 4
	if hidden:
		f |= 8
	return f


func _unpack_flags(f: int) -> void:
	crouching = (f & 1) != 0
	sprinting = (f & 2) != 0
	downed = (f & 4) != 0
	hidden = (f & 8) != 0
	head.position.y = 1.05 if crouching else 1.58
	body_mesh.scale.y = 0.72 if crouching else 1.0


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_sync(pos: Vector3, new_yaw: float, new_pitch: float, flags: int, item_id: String) -> void:
	if multiplayer.get_remote_sender_id() != owner_peer_id:
		return
	_target_pos = pos
	_target_yaw = new_yaw
	_target_pitch = new_pitch
	_unpack_flags(flags)
	if item_id != inventory.held_item:
		inventory.held_item = item_id
		_update_hand_mesh()


func teleport(pos: Vector3) -> void:
	global_position = pos
	_target_pos = pos
	velocity = Vector3.ZERO


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

func jump() -> void:
	if seated_boat == null and not downed and is_on_floor():
		velocity.y = JUMP_VELOCITY


func toggle_crouch() -> void:
	if downed:
		return
	crouching = not crouching
	if crouching:
		sprinting = false
	head.position.y = 1.05 if crouching else 1.58
	body_mesh.scale.y = 0.72 if crouching else 1.0


func toggle_sprint() -> void:
	if downed:
		return
	sprinting = not sprinting
	if sprinting:
		crouching = false
		head.position.y = 1.58
		body_mesh.scale.y = 1.0


func set_crouch(value: bool) -> void:
	if crouching != value:
		toggle_crouch()


func set_sprint(value: bool) -> void:
	if sprinting != value:
		toggle_sprint()


func _update_prompt() -> void:
	var prompt := ""
	_current_target = null
	if not downed and seated_boat == null and ray.is_colliding():
		var col := ray.get_collider()
		if col != null and col.has_method("get_prompt"):
			prompt = String(col.get_prompt(self))
			if prompt != "":
				_current_target = col
	if prompt == "" and not downed:
		var mate := _find_downed_teammate()
		if mate != null:
			prompt = "إحياء الزميل"
			_current_target = mate
	if prompt != _current_prompt:
		_current_prompt = prompt
		prompt_changed.emit(prompt)


func get_current_prompt() -> String:
	return _current_prompt


func try_interact() -> void:
	if downed:
		return
	if _current_target != null and is_instance_valid(_current_target):
		if _current_target.has_method("interact"):
			_current_target.interact(self)
		elif _current_target is GamePlayer:
			_start_revive(_current_target)


func _find_downed_teammate() -> GamePlayer:
	var best: GamePlayer = null
	var best_dist := 3.0
	for p in get_tree().get_nodes_in_group("players"):
		if p == self or not (p is GamePlayer) or not p.downed:
			continue
		var d := global_position.distance_to(p.global_position)
		if d < best_dist:
			best_dist = d
			best = p
	return best


func _start_revive(target: GamePlayer) -> void:
	if target == null or not target.downed:
		return
	if _revive_target == target:
		return
	_revive_target = target
	_revive_time = 0.0
	AudioManager.play("revive")
	GameState.notify("جارٍ إنقاذ %s..." % target.player_name)


func _can_fail_on_bleedout() -> bool:
	return NetworkManager.is_host() or NetworkManager.mode == NetworkManager.Mode.SOLO


func _update_hand_mesh() -> void:
	if inventory.held_item == "":
		hand_item_mesh.visible = false
		return
	hand_item_mesh.visible = true
	var mat := StandardMaterial3D.new()
	mat.albedo_color = ItemCatalog.color(inventory.held_item)
	hand_item_mesh.material_override = mat


func pickup_item(item_id: String) -> bool:
	if not inventory.pickup(item_id):
		GameState.notify("يداك مشغولتان. أسقط العنصر الحالي أولاً.")
		return false
	_update_hand_mesh()
	AudioManager.play("pickup")
	inventory_changed.emit()
	GameState.notify("حملت: %s" % ItemCatalog.display_name(item_id))
	return true


func drop_item() -> void:
	if downed or inventory.is_empty() or seated_boat != null:
		return
	var item_id := inventory.drop()
	_update_hand_mesh()
	inventory_changed.emit()
	AudioManager.play("drop")
	if GameState.game_world != null:
		GameState.game_world.spawn_dropped_item(item_id, global_position + (-transform.basis.z * 0.8))
	GameState.notify("أسقطت: %s" % ItemCatalog.display_name(item_id))


func use_item() -> void:
	if downed or inventory.is_empty():
		return
	if GameState.game_world != null:
		GameState.game_world.on_use_item(self, inventory.held_item)


# ---------------------------------------------------------------------------
# Downed / revived (host driven)
# ---------------------------------------------------------------------------

func set_downed_rpc(reason: String = "أمسك بك أحد الحراس") -> void:
	rpc("_rpc_downed", reason)


@rpc("any_peer", "call_local", "reliable")
func _rpc_downed(reason: String) -> void:
	if multiplayer.get_remote_sender_id() != 0 and multiplayer.get_remote_sender_id() != 1:
		return
	if downed:
		return
	downed = true
	downed_timer = DOWNED_TIME
	sprinting = false
	crouching = false
	if seated_boat != null:
		seated_boat.remove_player(self)
	downed_changed.emit()
	AudioManager.play("hit")
	GameState.notify("%s: %s" % [player_name, reason])
	if is_local:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


@rpc("any_peer", "call_local", "reliable")
func _rpc_revived() -> void:
	if not downed:
		return
	downed = false
	downed_timer = 0.0
	stamina.reset()
	downed_changed.emit()
	GameState.notify("%s عاد إلى الخدمة." % player_name)


func revive() -> void:
	rpc("_rpc_revived")


# ---------------------------------------------------------------------------
# Stats for the AI and HUD
# ---------------------------------------------------------------------------

func get_eye_position() -> Vector3:
	return global_position + Vector3(0, 1.05 if crouching else 1.55, 0)


func is_visible_to_guards() -> bool:
	return not hidden and not downed


func noise_level() -> float:
	if sprinting:
		return 1.0
	if crouching:
		return 0.2
	return 0.55
