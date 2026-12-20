class_name TalkingHeadPose
extends SkeletonModifier3D
## Apply small local turns after animation. Limb directions are in model space.
## No positions, bone lengths or root motion are written.

const LIMBS: Dictionary[String, String] = {
	"LeftUpperArm":"LeftLowerArm", "LeftLowerArm":"LeftHand",
	"RightUpperArm":"RightLowerArm", "RightLowerArm":"RightHand",
	"LeftUpperLeg":"LeftLowerLeg", "LeftLowerLeg":"LeftFoot",
	"RightUpperLeg":"RightLowerLeg", "RightLowerLeg":"RightFoot",
}
var goals: Dictionary[String, Quaternion] = {}
var filtered: Dictionary[String, Quaternion] = {}
var ages: Dictionary[String, float] = {}
var indices: Dictionary[String, int] = {}


func turn(bone: String, rotation: Quaternion) -> void:
	if rotation.is_finite() and rotation.is_normalized():
		goals[bone] = rotation
		ages[bone] = 0.0


func look(direction: Vector2) -> void:
	var offset: Quaternion = Quaternion.from_euler(Vector3(-.27 * direction.y, .38 * direction.x, 0.0))
	turn("eye_l", offset)
	turn("eye_r", offset)


func aim(bone: String, direction: Vector3) -> void:
	var rig: Skeleton3D = get_skeleton()
	if not is_instance_valid(rig) or not LIMBS.has(bone) or direction.length_squared() < .00001:
		return
	var start: int = rig.find_bone(bone)
	var end: int = rig.find_bone(LIMBS[bone])
	if start < 0 or end < 0:
		return
	var rest: Vector3 = rig.get_bone_global_rest(end).origin - rig.get_bone_global_rest(start).origin
	if not rest.is_zero_approx():
		turn(bone, Quaternion(rest.normalized(), direction.normalized()))


func _process_modification_with_delta(delta: float) -> void:
	var rig: Skeleton3D = get_skeleton()
	if not is_instance_valid(rig) or goals.is_empty():
		return
	# Parents must be posed before their children.
	for bone: String in goals.keys():
		if not indices.has(bone):
			indices[bone] = rig.find_bone(bone)
		var idx: int = indices[bone]
		ages[bone] += delta
		var lost: bool = ages[bone] > .24
		if idx < 0 or ages[bone] > 1.2:
			goals.erase(bone)
			filtered.erase(bone)
			ages.erase(bone)
			continue
		var current: Quaternion = filtered.get(bone, Quaternion.IDENTITY)
		var goal: Quaternion = Quaternion.IDENTITY if lost else goals[bone]
		var speed: float = 6.0 + 18.0 * clampf(current.angle_to(goal) / .20, 0.0, 1.0)
		var q: Quaternion = current.slerp(goal, 1.0 - exp(-delta * speed))
		filtered[bone] = q
		var base: Quaternion = rig.get_bone_pose_rotation(idx)
		if LIMBS.has(bone):
			var parent: int = rig.get_bone_parent(idx)
			if parent < 0:
				continue
			var frame: Quaternion = rig.get_bone_global_pose(parent).basis.get_rotation_quaternion()
			var target: Quaternion = frame.inverse() * q * rig.get_bone_global_rest(idx).basis.get_rotation_quaternion()
			var weight: float = clampf(1.0 - (ages[bone] - .24) / .2, 0.0, 1.0)
			rig.set_bone_pose_rotation(idx, base.slerp(target, weight))
		else:
			rig.set_bone_pose_rotation(idx, base * q)
