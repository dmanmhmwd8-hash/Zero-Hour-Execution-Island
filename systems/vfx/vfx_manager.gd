class_name VFXManager
extends Node3D
## VFXManager: pooled particle effects for dust, sparks, smoke, splashes and
## weather. Pools are created once and reused, so gameplay never allocates
## particle systems in the middle of a chase.

const QUALITY_BUDGET: Dictionary = {"low": 0.45, "medium": 0.75, "high": 1.0}
const POOL_SIZE: Dictionary = {"dust": 8, "sparks": 6, "smoke": 6, "splash": 8}
const POOL_DEFS: Dictionary = {
	"dust": {"amount": 10, "life": 0.85, "size": 0.14, "color": Color(0.72, 0.68, 0.6, 0.5), "gravity": Vector3(0, -0.4, 0), "velocity": 0.7, "spread": 40.0, "radius": 0.25},
	"sparks": {"amount": 14, "life": 0.45, "size": 0.06, "color": Color(1.0, 0.65, 0.2, 0.95), "gravity": Vector3(0, -5.0, 0), "velocity": 5.0, "spread": 55.0, "radius": 0.15},
	"smoke": {"amount": 10, "life": 1.7, "size": 0.42, "color": Color(0.55, 0.58, 0.62, 0.4), "gravity": Vector3(0, 0.7, 0), "velocity": 0.9, "spread": 25.0, "radius": 0.3},
	"splash": {"amount": 16, "life": 0.7, "size": 0.09, "color": Color(0.72, 0.86, 1.0, 0.8), "gravity": Vector3(0, -6.0, 0), "velocity": 2.6, "spread": 35.0, "radius": 0.35},
}

var _pools: Dictionary = {}  # kind -> Array[GPUParticles3D]
var _index: Dictionary = {}
var _rain: GPUParticles3D = null
var _weather: String = "clear"
var _quality: String = "medium"
var _world: Node3D = null


func setup(world: Node3D, quality: String = "medium") -> void:
	_world = world
	_quality = quality if QUALITY_BUDGET.has(quality) else "medium"
	if _pools.is_empty():
		_build_pools()
	_build_weather()
	set_quality(_quality)


func _build_pools() -> void:
	for kind in POOL_DEFS:
		var list: Array[GPUParticles3D] = []
		for i in int(POOL_SIZE.get(kind, 6)):
			var p := _make_emitter(String(kind), POOL_DEFS[kind])
			add_child(p)
			list.append(p)
		_pools[kind] = list
		_index[kind] = 0


func _make_material(color: Color, billboard: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
	return m


func _make_emitter(kind: String, def: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "VFX_%s" % kind
	p.amount = maxi(2, int(round(float(def["amount"]) * _budget())))
	p.lifetime = float(def["life"])
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.92
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-4, -3, -4), Vector3(8, 7, 8))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = float(def["radius"])
	pm.direction = Vector3(0, 1, 0)
	pm.spread = float(def["spread"])
	pm.initial_velocity_min = float(def["velocity"]) * 0.5
	pm.initial_velocity_max = float(def["velocity"]) * 1.4
	pm.gravity = def["gravity"]
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.color = def["color"]
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(float(def["size"]), float(def["size"]))
	quad.material = _make_material(def["color"])
	p.draw_pass_1 = quad
	return p


func _build_weather() -> void:
	if _rain != null and is_instance_valid(_rain):
		return
	_rain = GPUParticles3D.new()
	_rain.name = "Weather_Rain"
	_rain.amount = maxi(40, int(round(700.0 * _budget())))
	_rain.lifetime = 1.1
	_rain.preprocess = 0.8
	_rain.emitting = false
	_rain.local_coords = false
	_rain.visibility_aabb = AABB(Vector3(-28, -2, -28), Vector3(56, 32, 56))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 0.5, 22)
	pm.direction = Vector3(0.08, -1, 0.04)
	pm.spread = 4.0
	pm.initial_velocity_min = 16.0
	pm.initial_velocity_max = 23.0
	pm.gravity = Vector3(1.2, -5.0, 1.2)
	_rain.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.035, 0.6)
	quad.material = _make_material(Color(0.72, 0.84, 1.0, 0.55), false)
	_rain.draw_pass_1 = quad
	add_child(_rain)


func _budget() -> float:
	return float(QUALITY_BUDGET.get(_quality, 0.75))


func budget() -> float:
	return _budget()


func set_quality(quality: String) -> void:
	_quality = quality if QUALITY_BUDGET.has(quality) else "medium"
	for kind in _pools:
		var def: Dictionary = POOL_DEFS[kind]
		for p in _pools[kind]:
			(p as GPUParticles3D).amount = maxi(2, int(round(float(def["amount"]) * _budget())))
	if _rain != null and is_instance_valid(_rain):
		_rain.amount = maxi(40, int(round(700.0 * _budget())))


func pool_count(kind: String) -> int:
	if not _pools.has(kind):
		return 0
	return (_pools[kind] as Array).size()


func emit_burst(kind: String, pos: Vector3) -> bool:
	if not _pools.has(kind):
		return false
	var list: Array = _pools[kind]
	if list.is_empty():
		return false
	var idx := int(_index.get(kind, 0)) % list.size()
	_index[kind] = (idx + 1) % list.size()
	var p: GPUParticles3D = list[idx]
	if p == null or not is_instance_valid(p):
		return false
	p.global_position = pos
	p.restart()
	p.emitting = true
	return true


func set_weather(kind: String) -> void:
	_weather = "rain" if kind == "rain" else "clear"
	if _rain == null or not is_instance_valid(_rain):
		return
	_rain.emitting = _weather == "rain"


func is_weather_active() -> bool:
	return _weather == "rain"


func weather() -> String:
	return _weather


func _process(_delta: float) -> void:
	if _rain == null or not is_instance_valid(_rain) or not _rain.emitting:
		return
	var cam: Camera3D = null
	if _world != null and is_instance_valid(_world):
		cam = _world.get_viewport().get_camera_3d() if _world.is_inside_tree() else null
	elif is_inside_tree():
		cam = get_viewport().get_camera_3d()
	if cam != null:
		var cpos := cam.global_position
		_rain.global_position = Vector3(cpos.x, cpos.y + 14.0, cpos.z)
