class_name Vision
extends RefCounted
## Vision helpers for guard sight checks (line of sight, light, noise falloff).


static func has_line_of_sight(world: Node3D, from: Vector3, to: Vector3, exclude: Array[RID] = []) -> bool:
	if world == null or not world.is_inside_tree():
		return false
	var space := world.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = exclude
	var res := space.intersect_ray(q)
	return res.is_empty()


static func is_in_fov(guard_forward: Vector3, to_target: Vector3, half_angle_deg: float) -> bool:
	var flat_fwd := Vector3(guard_forward.x, 0, guard_forward.z).normalized()
	var flat_to := Vector3(to_target.x, 0, to_target.z).normalized()
	if flat_fwd == Vector3.ZERO or flat_to == Vector3.ZERO:
		return false
	var ang := rad_to_deg(flat_fwd.angle_to(flat_to))
	return ang <= half_angle_deg


static func noise_radius_for_activity(sprinting: bool, crouching: bool) -> float:
	if crouching:
		return 1.5
	if sprinting:
		return 11.0
	return 5.0
