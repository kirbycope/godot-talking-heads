extends GutTest
## The demo: its head has every key TalkingHead moves, and its controls reach the head.

const DEMO: PackedScene = preload("res://addons/talking_heads/scenes/demo/demo.tscn")


func test_the_demo_head_has_every_key() -> void:
	var model: Node = (load("res://addons/talking_heads/assets/demo_head.glb") as PackedScene).instantiate()
	var faces: Array[MeshInstance3D] = TalkingHead.find_face_meshes(model)
	assert_eq(faces.size(), 4, "mouth, eyelids, brows and tongue")
	for shape: StringName in TalkingHead.SHAPES:
		assert_true(faces.any(func(mesh: MeshInstance3D) -> bool: return mesh.find_blend_shape_by_name(shape) != -1), "has %s" % shape)
	model.free()


func test_the_demo_finds_its_head() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	var talker: TalkingHead = demo.get_node("TalkingHead")
	assert_eq(talker.meshes.size(), 4)
	assert_eq(talker.voice, demo.get_node("Voice"))
	assert_eq(talker.voice.bus, talker.listen_bus, "the voice plays where the head listens")


func test_the_controls_reach_the_head() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	var talker: TalkingHead = demo.get_node("TalkingHead")
	var hold: OptionButton = demo.get_node("UI/Panel/Rows/Hold")
	assert_gt(hold.item_count, TalkingHead.SHAPES.size() + 1, "includes the extended expressions")
	(demo.get_node("UI/Panel/Rows/Mood") as HSlider).value = -0.5
	assert_eq(talker.mood, -0.5)
	hold.select(10)
	hold.item_selected.emit(10)
	assert_eq(talker.hold, TalkingHead.SHAPES[9])
	(demo.get_node("UI/Panel/Rows/Say") as Button).pressed.emit()
	assert_gt(talker.cue_times.size(), 0, "say a line takes its cues")
	assert_not_null(talker.voice.stream)
	(demo.get_node("UI/Panel/Rows/Babble") as Button).pressed.emit()
	assert_eq(talker.cue_times.size(), 0, "babble has none")
	(demo.get_node("UI/Panel/Rows/Blink") as Button).pressed.emit()
	assert_eq(talker.blink_time, 0.0, "blink starts one")


func test_the_made_up_voice_lasts_as_long_as_the_line() -> void:
	var wav: AudioStreamWAV = preload("res://addons/talking_heads/scenes/demo/demo.gd").voice_for("0.00\tX\n0.20\tD\n1.00\tX\n")
	assert_almost_eq(wav.get_length(), 1.0, 0.01)


func test_the_copy_switches_explain_themselves_off_the_web() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	(demo.get_node("Mimic") as TalkingHeadMimic).python = "" # Never open a real camera in tests.
	var webcam: CheckButton = demo.get_node("UI/Panel/Rows/Webcam")
	webcam.button_pressed = true
	assert_string_contains((demo.get_node("UI/Panel/Rows/MimicStatus") as Label).text, "web build")
	assert_eq((demo.get_node("Mimic") as TalkingHeadMimic).head, demo.get_node("TalkingHead"))


func test_webcam_moves_head_eyes_and_tongue_without_a_skeleton() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	var mimic: TalkingHeadMimic = demo.get_node("Mimic")
	var talker: TalkingHead = mimic.head
	var model: Node3D = demo.get_node("Head")
	var pupil: Node3D = model.get_node("Pupil")
	var rest: Vector3 = pupil.position
	var state: Dictionary = {"camera": "on", "microphone": "off", "aspect": 1.0,
		"head": [[0,.5,0], [1,.5,0], [.5,0,0], [.5,1,0]],
		"face": {"eyeLookOutLeft": 1.0, "browDownRight": .8, "tongueOut": .8,
			"tongueCurl": -.5, "tongueYaw": .6, "tongueRoll": -.3}}
	mimic.consume(state)
	state.head[1][2] = .4
	mimic.consume(state)
	talker._process(.1)
	demo._process(.1)
	assert_gt(model.quaternion.angle_to(Quaternion.IDENTITY), .1)
	assert_lt(pupil.position.x, rest.x)
	assert_gt(talker.weights[&"tongueOut"], .6)
	assert_gt(talker.weights[&"tongueRight"], .2)
	assert_gt(talker.weights[&"tongueDown"], .1)
	assert_gt(talker.weights[&"tongueRollLeft"], .05)
	assert_gt(talker.weights[&"browDownLeft"], .6)
	assert_gt(talker.weights[&"jawOpen"], .5)
	state.face["eyeBlinkLeft"] = .42
	mimic.consume(state)
	talker._process(.1)
	demo._process(.1)
	assert_lt(pupil.position.z, rest.z - .002, "the pupil recedes during a partial blink")
	mimic.consume({"camera": "on", "microphone": "off", "face": null, "head": null})
	talker._process(1.0)
	demo._process(1.0)
	assert_almost_eq(talker.weights[&"tongueOut"], 0.0, .001)
	assert_true(model.quaternion.is_equal_approx(Quaternion.IDENTITY))


func test_manual_tongue_and_partial_extension() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	var mimic: TalkingHeadMimic = demo.get_node("Mimic")
	var talker: TalkingHead = mimic.head
	var pose: Dictionary = mimic.map_face({"tongueOut": .29, "tongueYaw": .9})
	assert_eq(pose[&"tongueOut"], .29)
	assert_eq(pose[&"tongueLeft"], 0.0)
	assert_eq(pose[&"tongueRight"], 0.0)
	assert_gt(pose[&"tongueStraight"], .25)
	mimic.mirror = false
	pose = mimic.map_face({"tongueOut": .9, "tongueYaw": .9})
	assert_gt(pose[&"tongueLeft"], .5)
	var hold: OptionButton = demo.get_node("UI/Panel/Rows/Hold")
	for i: int in hold.item_count:
		if hold.get_item_text(i) == "tongueRight":
			hold.item_selected.emit(i)
	talker._process(.5)
	assert_eq(talker.hold, &"tongueRight")
	assert_gt(talker.weights[&"tongueOut"], .95)
	assert_gt(talker.weights[&"jawOpen"], .65)


func test_a_round_vowel_uses_the_lip_opening_only_once() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	var mimic: TalkingHeadMimic = demo.get_node("Mimic")
	var face: Dictionary = mimic.map_face({"mouthPucker": 1.0, "mouthFunnel": .5, "lipGap": .22, "jawOpen": .42})
	assert_almost_eq(face[&"jawOpen"], .2464, .001)
	assert_eq(face[&"viseme_O"], 0.0)
	assert_lt(face[&"mouthPucker"], .7)
