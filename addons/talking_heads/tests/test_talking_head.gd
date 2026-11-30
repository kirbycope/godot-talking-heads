extends GutTest
## TalkingHead: reading Rhubarb Lip Sync cues, choosing shapes, finding a face and moving it.

const HEAD: String = "res://addons/talking_heads/assets/demo_head.glb"
## The example in Rhubarb Lip Sync's README, for a recording of "Hi."
const HI: String = "0.00\tX\n0.05\tD\n0.27\tC\n0.31\tB\n0.43\tX\n0.47\tX\n"

var talker: TalkingHead


func before_each() -> void:
	talker = TalkingHead.new()
	talker.listen_bus = &""
	add_child_autofree(talker)


func head() -> Node3D:
	var model: Node3D = (load(HEAD) as PackedScene).instantiate()
	add_child_autofree(model)
	return model


func weight(mesh: MeshInstance3D, shape: StringName) -> float:
	return mesh.get_blend_shape_value(mesh.find_blend_shape_by_name(shape))


## The found face mesh of that name.
func found(mesh_name: StringName) -> MeshInstance3D:
	for mesh: MeshInstance3D in talker.meshes:
		if mesh.name == mesh_name:
			return mesh
	return null


func test_reads_rhubarb_cues() -> void:
	talker.set_cues(HI)
	assert_eq(talker.cue_times.size(), 6)
	assert_eq(talker.shape_at(0.0), &"", "X is the rest pose")
	assert_eq(talker.shape_at(0.1), &"viseme_aa", "D is wide open")
	assert_eq(talker.shape_at(0.28), &"viseme_E", "C is open")
	assert_eq(talker.shape_at(0.35), &"viseme_kk", "B is teeth together")
	assert_eq(talker.shape_at(0.5), &"", "the line ends at rest")


func test_skips_lines_that_are_not_cues() -> void:
	talker.set_cues("\n# a comment\n0.10\tF\r\n\n")
	assert_eq(talker.cue_times.size(), 1)
	assert_eq(talker.shape_at(0.2), &"viseme_U")


func test_every_rhubarb_shape_is_a_key_it_moves() -> void:
	for letter: String in TalkingHead.RHUBARB:
		var shape: StringName = TalkingHead.RHUBARB[letter]
		assert_true(shape == &"" or shape in TalkingHead.SHAPES, "%s maps to a key the head moves" % letter)


func test_a_line_shows_its_cue() -> void:
	talker.set_cues(HI)
	assert_eq(talker.target_weights(0.1, 0.9), {&"viseme_aa": 1.0} as Dictionary[StringName, float], "cues win over loudness")


func test_without_a_line_the_jaw_follows_the_loudness() -> void:
	assert_eq(talker.target_weights(-1.0, 0.4)[&"jawOpen"], 0.4)


func test_mood_smiles_and_frowns() -> void:
	talker.mood = 0.5
	assert_eq(talker.target_weights(-1.0, 0.0)[&"mouthSmile"], 0.5)
	talker.mood = -1.0
	var target: Dictionary[StringName, float] = talker.target_weights(-1.0, 0.0)
	assert_eq(target[&"mouthFrown"], 1.0)
	assert_false(target.has(&"mouthSmile"))


func test_hold_keeps_a_shape_on() -> void:
	talker.hold = &"mouthPucker"
	assert_eq(talker.target_weights(-1.0, 0.0)[&"mouthPucker"], 1.0)
	talker.set_cues(HI)
	assert_eq(talker.target_weights(0.1, 0.0)[&"mouthPucker"], 1.0, "and keeps it while talking")


func test_finds_the_face_of_a_model() -> void:
	talker.find_face_in(head())
	assert_eq(talker.meshes.size(), 2, "the mouth, and the eyelids, which have only the blinks")
	assert_not_null(found(&"Mouth"))
	assert_not_null(found(&"Eyelids"))


func test_finds_a_face_already_beside_it() -> void:
	var parent: Node3D = Node3D.new()
	add_child_autofree(parent)
	parent.add_child((load(HEAD) as PackedScene).instantiate())
	var beside: TalkingHead = TalkingHead.new()
	beside.listen_bus = &""
	parent.add_child(beside)
	assert_eq(beside.meshes.size(), 2, "found in _ready")


func test_a_faceless_node_keeps_the_face() -> void:
	talker.find_face_in(head())
	talker.find_face_in(autofree(Node3D.new()))
	assert_eq(talker.meshes.size(), 2)


func test_moves_the_mesh_and_eases_back() -> void:
	talker.find_face_in(head())
	talker.mood = 1.0
	for i: int in 20:
		talker._process(0.05)
	assert_gt(weight(found(&"Mouth"), &"mouthSmile"), 0.95)
	talker.mood = 0.0
	for i: int in 20:
		talker._process(0.05)
	assert_lt(weight(found(&"Mouth"), &"mouthSmile"), 0.05, "it eases back when no longer wanted")


func test_forgets_a_model_taken_off() -> void:
	var model: Node3D = (load(HEAD) as PackedScene).instantiate()
	add_child(model)
	talker.find_face_in(model)
	model.free()
	talker._process(0.05)
	assert_eq(talker.meshes.size(), 0)


func test_say_plays_the_line_with_its_cues() -> void:
	talker.voice = AudioStreamPlayer3D.new()
	talker.add_child(talker.voice)
	var line: AudioStreamWAV = AudioStreamWAV.new()
	talker.say(line, HI)
	assert_eq(talker.voice.stream, line)
	assert_eq(talker.cue_times.size(), 6)


func test_say_without_cues_clears_the_last_line() -> void:
	talker.set_cues(HI)
	talker.say(AudioStreamWAV.new())
	assert_eq(talker.cue_times.size(), 0, "the jaw follows the loudness instead")


func test_makes_its_bus_with_an_analyzer() -> void:
	talker.listen_bus = &"TalkingHeadsTest"
	talker.ensure_bus()
	var bus: int = AudioServer.get_bus_index(&"TalkingHeadsTest")
	assert_ne(bus, -1, "the bus is made")
	assert_true(AudioServer.get_bus_effect(bus, 0) is AudioEffectSpectrumAnalyzer, "with an analyzer on it")
	talker.ensure_bus()
	assert_eq(AudioServer.get_bus_effect_count(bus), 1, "and a second call adds nothing")
	AudioServer.remove_bus(bus)


func test_gives_an_existing_bus_an_analyzer() -> void:
	AudioServer.add_bus()
	var bus: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, &"TalkingHeadsPlain")
	talker.listen_bus = &"TalkingHeadsPlain"
	talker.ensure_bus()
	assert_eq(AudioServer.get_bus_index(&"TalkingHeadsPlain"), bus, "no second bus of that name")
	assert_true(AudioServer.get_bus_effect(bus, 0) is AudioEffectSpectrumAnalyzer)
	AudioServer.remove_bus(bus)


func test_a_blink_closes_both_eyes_and_opens_them() -> void:
	talker.find_face_in(head())
	talker.blinks = false
	talker.blink_length = 0.2
	talker.blink()
	talker._process(0.1)
	assert_almost_eq(weight(found(&"Eyelids"), &"eyeBlinkLeft"), 1.0, 0.01, "shut halfway through")
	assert_almost_eq(weight(found(&"Eyelids"), &"eyeBlinkRight"), 1.0, 0.01)
	talker._process(0.1)
	talker._process(0.05)
	assert_almost_eq(weight(found(&"Eyelids"), &"eyeBlinkLeft"), 0.0, 0.05, "and open again after")
	assert_eq(talker.blink_time, -1.0)


func test_blink_amount_rises_and_falls() -> void:
	talker.blink_length = 0.2
	assert_eq(talker.blink_amount(), 0.0, "between blinks")
	talker.blink_time = 0.05
	assert_almost_eq(talker.blink_amount(), sin(PI * 0.25), 0.001)
	talker.blink_time = 0.1
	assert_almost_eq(talker.blink_amount(), 1.0, 0.001)


func test_blinks_by_itself() -> void:
	talker.find_face_in(head())
	talker.blink_every = Vector2(0.5, 0.5)
	talker.until_blink = 0.5
	var closed: bool = false
	for i: int in 40:
		talker._process(0.02)
		closed = closed or talker.blink_amount() > 0.9
	assert_true(closed, "a blink came within the wait")


func test_does_not_blink_when_told_not_to() -> void:
	talker.find_face_in(head())
	talker.blinks = false
	talker.until_blink = 0.1
	for i: int in 50:
		talker._process(0.02)
	assert_eq(talker.blink_time, -1.0)
	assert_eq(weight(found(&"Eyelids"), &"eyeBlinkLeft"), 0.0)


func test_hold_winks() -> void:
	talker.hold = &"eyeBlinkLeft"
	var target: Dictionary[StringName, float] = talker.target_weights(-1.0, 0.0)
	assert_eq(target[&"eyeBlinkLeft"], 1.0)
	assert_false(target.has(&"eyeBlinkRight"))
