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
	assert_eq(talker.meshes.size(), 1)
	assert_eq(talker.meshes[0].name, &"Mouth")


func test_finds_a_face_already_beside_it() -> void:
	var parent: Node3D = Node3D.new()
	add_child_autofree(parent)
	parent.add_child((load(HEAD) as PackedScene).instantiate())
	var beside: TalkingHead = TalkingHead.new()
	beside.listen_bus = &""
	parent.add_child(beside)
	assert_eq(beside.meshes.size(), 1, "found in _ready")


func test_a_faceless_node_keeps_the_face() -> void:
	talker.find_face_in(head())
	talker.find_face_in(autofree(Node3D.new()))
	assert_eq(talker.meshes.size(), 1)


func test_moves_the_mesh_and_eases_back() -> void:
	talker.find_face_in(head())
	talker.mood = 1.0
	for i: int in 20:
		talker._process(0.05)
	assert_gt(weight(talker.meshes[0], &"mouthSmile"), 0.95)
	talker.mood = 0.0
	for i: int in 20:
		talker._process(0.05)
	assert_lt(weight(talker.meshes[0], &"mouthSmile"), 0.05, "it eases back when no longer wanted")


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
