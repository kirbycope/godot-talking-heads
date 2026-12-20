extends GutTest
## The demo: its head has every key TalkingHead moves, and its controls reach the head.

const DEMO: PackedScene = preload("res://addons/talking_heads/scenes/demo/demo.tscn")


func test_the_demo_head_has_every_key() -> void:
	var model: Node = (load("res://addons/talking_heads/assets/demo_head.glb") as PackedScene).instantiate()
	var faces: Array[MeshInstance3D] = TalkingHead.find_face_meshes(model)
	assert_eq(faces.size(), 2, "the mouth and the eyelids")
	for shape: StringName in TalkingHead.SHAPES:
		assert_true(faces.any(func(mesh: MeshInstance3D) -> bool: return mesh.find_blend_shape_by_name(shape) != -1), "has %s" % shape)
	model.free()


func test_the_demo_finds_its_head() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	var talker: TalkingHead = demo.get_node("TalkingHead")
	assert_eq(talker.meshes.size(), 2)
	assert_eq(talker.voice, demo.get_node("Voice"))
	assert_eq(talker.voice.bus, talker.listen_bus, "the voice plays where the head listens")


func test_the_controls_reach_the_head() -> void:
	var demo: Node3D = add_child_autofree(DEMO.instantiate())
	var talker: TalkingHead = demo.get_node("TalkingHead")
	var hold: OptionButton = demo.get_node("UI/Panel/Rows/Hold")
	assert_eq(hold.item_count, TalkingHead.SHAPES.size() + 1, "every shape and Nothing")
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
