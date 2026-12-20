extends GutTest


func test_emotes_add_to_speech_and_respect_closure() -> void:
	var head := TalkingHead.new()
	autofree(head)
	head.expression = "laughing"
	var frame: Dictionary[StringName,float] = {&"viseme_PP":1.0}
	head.mix_expression(frame)
	assert_false(frame.has(&"jawOpen"))
	assert_gt(frame[&"eyeSquintLeft"], .5)
	assert_gt(frame[&"mouthSmile"], .5)
	head.expression = "skeptical"
	frame.clear()
	head.mix_expression(frame)
	assert_true(frame.has(&"browOuterUpLeft"))
	assert_false(frame.has(&"browOuterUpRight"))


func test_pose_and_gaze_follow_the_mirror_setting() -> void:
	var mimic := TalkingHeadMimic.new()
	autofree(mimic)
	var scores: Dictionary = {"eyeLookOutLeft":.9,"browDownRight":.8,"jawLeft":.2,"mouthSmileLeft":.5}
	var frame: Dictionary = mimic.map_face(scores)
	assert_eq(frame[&"browDownLeft"], .8)
	assert_eq(frame[&"jawRight"], .2)
	assert_almost_eq(frame[&"mouthSmileRight"], .7, .001)
	assert_lt(mimic.gaze(scores).x, 0.0)
	mimic.mirror = false
	assert_gt(mimic.gaze(scores).x, 0.0)
	var initial: Quaternion = mimic.orientation("Head",Vector3.RIGHT,Vector3.UP)
	assert_almost_eq(initial.angle_to(Quaternion.IDENTITY),0.0,.001)
	var turn: Quaternion = mimic.orientation("Head",Vector3(1,0,.5),Vector3.UP)
	assert_gt(turn.angle_to(initial),.2)
	mimic.recenter()
	assert_almost_eq(mimic.orientation("Head",Vector3(1,0,.5),Vector3.UP).angle_to(initial),0.0,.001)


func test_lost_bones_return_to_animation() -> void:
	var rig := Skeleton3D.new()
	rig.add_bone("Head")
	var pose := TalkingHeadPose.new()
	rig.add_child(pose)
	add_child_autofree(rig)
	pose.turn("Head",Quaternion(Vector3.UP,.5))
	pose._process_modification_with_delta(.1)
	assert_gt(rig.get_bone_pose_rotation(0).angle_to(Quaternion.IDENTITY),.2)
	rig.reset_bone_poses()
	pose._process_modification_with_delta(1.3)
	assert_true(pose.goals.is_empty())
	assert_eq(rig.get_bone_pose_rotation(0),Quaternion.IDENTITY)
