extends CharacterBody3D
class_name Guard
## Prison guard AI. Only the host runs the AI; clients follow synced state.
## Awareness grows from sight (distance, cone, light, stance) and sounds.

enum State { PATROL, SUSPICIOUS, INVESTIGATE, SEARCH, CHASE, ALERT, RETURN }

const PATROL_SPEED := 2.2
const INVESTIGATE_SPEED := 3.1
const CHASE_SPEED := 4.7
const VISION_RANGE := 16.0
const VISION_HALF_ANGLE := 34.0
const CATCH_DISTANCE := 1.7
const SYNC_INTERVAL := 0.1
const GRAVITY := 15.0

var guard_id: int = 0
var waypoints: Array[Vector3] = []
var waypoint_index: int = 0
var state: State = State.PATROL
var state_timer: float = 0.0
var awareness: Dictionary = {}
var target_player: GamePlayer = null
var last_known_pos: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var day_scale: float = 1.0
var catch_cooldown: float = 0.0
var _ai_active: bool = false
var _wait_timer: float = 0.0
var _sync_accum: float = 0.0
var _scan_dir: float = 1.0
var _target_pos: Vector3 = Vector3.ZERO
var _target_yaw: float = 0.0
var _lost_timer: float = 0.0
var _vision_modifier: float = 1.0
var difficulty_scale: float = 1.0

var body_mesh: Node3D
var torch: SpotLight3D
var state_label: Label3D
var _guard_anim: AnimationPlayer = null
var _guard_anim_name: String = ""


func setup(id: int, path_points: Array[Vector3], scale_factor: float) -> void:
	guard_id = id
	waypoints = path_points
	day_scale = scale_factor
	name = "Guard_%d" % id


func _ready() -> void:
	add_to_group("guards")
	collision_layer = 1
	collision_mask = 1
	_target_pos = global_position
	_ai_active = NetworkManager.is_host()
	difficulty_scale = Balance.difficulty_awareness(Balance.difficulty_from_settings())
	_build_nodes()


func _build_nodes() -> void:
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.38
	shape.height = 1.85
	col.shape = shape
	col.position = Vector3(0, 0.92, 0)
	add_child(col)

	# Real CC0 KayKit Knight model as the prison guard, with a cold tint so it
	# reads as a military guard at night. Falls back to the old capsule.
	var guard_model: Node3D = null
	if AssetLibrary != null and AssetLibrary.real_available and AssetLibrary.real_has("characters", "guard"):
		guard_model = AssetLibrary.instantiate_character("guard", 1.92, Color(0.72, 0.8, 0.95))
	if guard_model != null:
		body_mesh = guard_model
		add_child(guard_model)
		_guard_anim = guard_model.get_meta("animation_player", null) as AnimationPlayer
		if _guard_anim != null:
			_guard_anim.play("Idle")
			_guard_anim_name = "Idle"
	else:
		var fallback := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.36
		capsule.height = 1.8
		fallback.mesh = capsule
		fallback.position = Vector3(0, 0.92, 0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.13, 0.17, 0.24)
		mat.roughness = 0.8
		fallback.material_override = mat
		add_child(fallback)
		body_mesh = fallback

		# Cap so guards read as military at a distance.
		var cap := MeshInstance3D.new()
		var cap_mesh := CylinderMesh.new()
		cap_mesh.top_radius = 0.2
		cap_mesh.bottom_radius = 0.24
		cap_mesh.height = 0.16
		cap.mesh = cap_mesh
		cap.position = Vector3(0, 1.86, 0)
		var cap_mat := StandardMaterial3D.new()
		cap_mat.albedo_color = Color(0.08, 0.1, 0.14)
		cap.material_override = cap_mat
		add_child(cap)

	torch = SpotLight3D.new()
	torch.position = Vector3(0.25, 1.4, -0.3)
	torch.light_color = Color(1.0, 0.93, 0.72)
	torch.light_energy = 2.2
	torch.spot_range = 15.0
	torch.spot_angle = 28.0
	torch.shadow_enabled = false
	add_child(torch)

	state_label = Label3D.new()
	state_label.position = Vector3(0, 2.2, 0)
	state_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	state_label.font_size = 48
	state_label.pixel_size = 0.004
	state_label.modulate = Color(1.0, 0.85, 0.5)
	state_label.visible = false
	add_child(state_label)


func _process(_delta: float) -> void:
	if _guard_anim == null:
		return
	var moving := Vector2(velocity.x, velocity.z).length() > 0.3
	var target := "Idle"
	if state == State.CHASE and moving:
		target = "Running_A"
	elif moving:
		target = "Walking_A"
	if target != _guard_anim_name and _guard_anim.has_animation(target):
		_guard_anim.play(target, 0.15)
		_guard_anim_name = target


func _physics_process(delta: float) -> void:
	catch_cooldown = maxf(0.0, catch_cooldown - delta)
	if _ai_active:
		_tick_ai(delta)
		_move(delta)
		if NetworkManager.mode != NetworkManager.Mode.SOLO and multiplayer.multiplayer_peer != null:
			_sync_accum += delta
			if _sync_accum >= SYNC_INTERVAL:
				_sync_accum = 0.0
				rpc("_rpc_guard_sync", global_position, yaw, int(state))
	else:
		global_position = global_position.lerp(_target_pos, clampf(delta * 10.0, 0.0, 1.0))
		yaw = lerp_angle(yaw, _target_yaw, clampf(delta * 10.0, 0.0, 1.0))
	rotation.y = yaw


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_guard_sync(pos: Vector3, new_yaw: float, state_int: int) -> void:
	_target_pos = pos
	_target_yaw = new_yaw
	state = state_int as State


# ---------------------------------------------------------------------------
# AI (host only)
# ---------------------------------------------------------------------------

func _tick_ai(delta: float) -> void:
	_vision_modifier = GameState.game_world.get_visibility_modifier() if GameState.game_world != null else 1.0
	state_timer -= delta
	match state:
		State.PATROL:
			_tick_patrol(delta)
			_scan_players(delta)
		State.SUSPICIOUS:
			_tick_alerted_movement(delta, INVESTIGATE_SPEED)
			_scan_players(delta)
			if state_timer <= 0.0 and state == State.SUSPICIOUS:
				_change_state(State.INVESTIGATE, 14.0)
		State.INVESTIGATE:
			_tick_alerted_movement(delta, INVESTIGATE_SPEED)
			_scan_players(delta)
			if state_timer <= 0.0 and state == State.INVESTIGATE:
				_change_state(State.SEARCH, 8.0)
		State.SEARCH:
			_tick_alerted_movement(delta, INVESTIGATE_SPEED)
			_scan_players(delta)
			if state_timer <= 0.0 and state == State.SEARCH:
				_change_state(State.RETURN, 0.0)
		State.CHASE:
			_tick_chase(delta)
		State.ALERT:
			_scan_players(delta)
			if state_timer <= 0.0 and state == State.ALERT:
				_change_state(State.RETURN, 0.0)
		State.RETURN:
			_tick_return(delta)
			_scan_players(delta)


func _tick_patrol(delta: float) -> void:
	if waypoints.is_empty():
		return
	if _wait_timer > 0.0:
		_wait_timer -= delta
		yaw += _scan_dir * delta * 0.9
		velocity.x = 0
		velocity.z = 0
		if _wait_timer <= 0.0:
			waypoint_index = (waypoint_index + 1) % waypoints.size()
		return
	var target := waypoints[waypoint_index]
	var to_target := target - global_position
	to_target.y = 0
	if to_target.length() < 0.6:
		_wait_timer = 1.6
		return
	var dir := to_target.normalized()
	yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), clampf(delta * 5.0, 0.0, 1.0))
	velocity.x = dir.x * PATROL_SPEED
	velocity.z = dir.z * PATROL_SPEED


func _tick_alerted_movement(delta: float, speed: float) -> void:
	var to_target := last_known_pos - global_position
	to_target.y = 0
	if to_target.length() > 1.0:
		var dir := to_target.normalized()
		yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), clampf(delta * 7.0, 0.0, 1.0))
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
	else:
		velocity.x = 0
		velocity.z = 0
		yaw += _scan_dir * delta * 1.4


func _tick_return(_delta: float) -> void:
	if waypoints.is_empty():
		_change_state(State.PATROL, 0.0)
		return
	var target := waypoints[waypoint_index]
	var to_target := target - global_position
	to_target.y = 0
	if to_target.length() < 1.0:
		_change_state(State.PATROL, 0.0)
		return
	var dir := to_target.normalized()
	yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), clampf(_delta * 5.0, 0.0, 1.0))
	velocity.x = dir.x * PATROL_SPEED
	velocity.z = dir.z * PATROL_SPEED


func _scan_players(delta: float) -> void:
	if state == State.CHASE:
		return
	var world := GameState.game_world
	if world == null:
		return
	var eye := global_position + Vector3(0, 1.5, 0)
	var forward := -transform.basis.z
	var range_now := VISION_RANGE * _vision_modifier
	for p in get_tree().get_nodes_in_group("players"):
		if not (p is GamePlayer):
			continue
		var pl := p as GamePlayer
		if not pl.is_visible_to_guards():
			continue
		var chest := pl.global_position + Vector3(0, 1.0, 0)
		var dist := eye.distance_to(chest)
		if dist > range_now:
			_decay_awareness(pl.player_id, delta)
			continue
		if not Vision.is_in_fov(forward, chest - eye, VISION_HALF_ANGLE):
			_decay_awareness(pl.player_id, delta)
			continue
		var rid := get_rid()
		if not _clear_line(eye, chest, rid):
			_decay_awareness(pl.player_id, delta)
			continue
		# Light, stance, noise, day and difficulty modify how fast a player is noticed.
		var light_factor: float = float(world.get_light_factor(pl.global_position))
		var rate: float = Balance.awareness_rate(dist, range_now, light_factor, pl.crouching, pl.noise_level(), day_scale * difficulty_scale)
		var aw: float = float(awareness.get(pl.player_id, 0.0)) + rate * delta
		awareness[pl.player_id] = minf(aw, 1.05)
		if aw >= 1.0:
			_start_chase(pl)
			return
		elif aw >= 0.38 and state == State.PATROL:
			last_known_pos = pl.global_position
			_change_state(State.SUSPICIOUS, 6.0)
			GameState.notify("أحد الحراس يشك في شيء ما...")
		elif aw >= 0.38 and state == State.SUSPICIOUS:
			last_known_pos = pl.global_position


func _clear_line(from: Vector3, to: Vector3, exclude: RID) -> bool:
	var world := GameState.game_world
	if world == null:
		return false
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [exclude]
	var res: Dictionary = space.intersect_ray(q)
	if res.is_empty():
		return true
	# A player body blocking the ray still counts as visible.
	return res.get("collider") is GamePlayer


func _decay_awareness(pid: int, delta: float) -> void:
	if awareness.has(pid):
		var v := float(awareness[pid]) - delta * 0.35
		if v <= 0.0:
			awareness.erase(pid)
		else:
			awareness[pid] = v


func _start_chase(target: GamePlayer) -> void:
	target_player = target
	last_known_pos = target.global_position
	_lost_timer = 0.0
	_change_state(State.CHASE, 0.0)
	AudioManager.play("alarm")
	GameState.notify("%s رآك! اهرب أو اختبئ." % ("حارس" if target == null else "أحد الحراس"))


func _tick_chase(delta: float) -> void:
	var world := GameState.game_world
	if target_player == null or not is_instance_valid(target_player):
		_change_state(State.SEARCH, 8.0)
		return
	if not target_player.is_visible_to_guards() or target_player.downed:
		_lost_timer += delta
		if _lost_timer > 3.0:
			_change_state(State.SEARCH, 9.0)
			return
	else:
		var eye := global_position + Vector3(0, 1.5, 0)
		if _clear_line(eye, target_player.get_eye_position(), get_rid()):
			last_known_pos = target_player.global_position
			_lost_timer = 0.0
		else:
			_lost_timer += delta
			if _lost_timer > 5.0:
				_change_state(State.SEARCH, 9.0)
				return
	var to_target := last_known_pos - global_position
	to_target.y = 0
	var dist := to_target.length()
	if dist > 0.4:
		var dir := to_target.normalized()
		yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), clampf(delta * 9.0, 0.0, 1.0))
		velocity.x = dir.x * CHASE_SPEED
		velocity.z = dir.z * CHASE_SPEED
	else:
		velocity.x = 0
		velocity.z = 0
	# Catch check.
	if catch_cooldown <= 0.0 and not target_player.downed:
		var flat_dist := Vector2(global_position.x - target_player.global_position.x, global_position.z - target_player.global_position.z).length()
		if flat_dist <= CATCH_DISTANCE and world != null:
			catch_cooldown = 2.0
			world.on_player_caught(target_player, self)
			_change_state(State.RETURN, 0.0)


func _change_state(new_state: State, timer: float) -> void:
	state = new_state
	state_timer = timer
	state_label.text = state_name(new_state)
	state_label.visible = new_state != State.PATROL
	if new_state == State.PATROL:
		_wait_timer = 0.0


static func state_name(s: State) -> String:
	match s:
		State.PATROL: return "دورية"
		State.SUSPICIOUS: return "شك"
		State.INVESTIGATE: return "تحقيق"
		State.SEARCH: return "بحث"
		State.CHASE: return "مطاردة"
		State.ALERT: return "إنذار"
		State.RETURN: return "عودة"
	return ""


func hear_noise(pos: Vector3, radius: float) -> void:
	if not _ai_active:
		return
	if state == State.CHASE:
		return
	var dist := global_position.distance_to(pos)
	var effective_radius := radius * Balance.guard_hearing_multiplier(GameState.day)
	if dist <= effective_radius:
		last_known_pos = pos
		if state == State.PATROL or state == State.SUSPICIOUS or state == State.RETURN:
			_change_state(State.INVESTIGATE, 12.0)
		elif state == State.INVESTIGATE or state == State.SEARCH:
			state_timer = maxf(state_timer, 8.0)


func force_distracted(duration: float) -> void:
	if not _ai_active:
		return
	# A rare opportunity: the guard turns away for a short time.
	state = State.ALERT
	state_timer = duration
	velocity.x = 0
	velocity.z = 0
	awkward_rotation()


func awkward_rotation() -> void:
	yaw += PI * 0.5


func _move(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = -0.5
	move_and_slide()


func get_alarm_contribution() -> int:
	match state:
		State.CHASE: return 4
		State.ALERT: return 3
		State.INVESTIGATE, State.SEARCH: return 2
		State.SUSPICIOUS: return 1
	return 0


func set_patrol_path(points: Array[Vector3]) -> void:
	waypoints = points
	waypoint_index = 0
