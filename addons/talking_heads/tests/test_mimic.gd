extends GutTest
## TalkingHeadMimic's side that runs in Godot: turning the camera's face scores and the microphone's loudness
## into the head's keys, and following them through TalkingHead.track(). The browser side needs a camera and a
## person, so it is checked in a browser instead.

var mimic: TalkingHeadMimic
var talker: TalkingHead


func before_each() -> void:
	talker = TalkingHead.new()
	talker.listen_bus = &""
	add_child_autofree(talker)
	mimic = TalkingHeadMimic.new()
	mimic.head = talker
	add_child_autofree(mimic)


func test_mirrors_the_eyes() -> void:
	var face: Dictionary[StringName, float] = mimic.map_face({"eyeBlinkLeft": 0.9, "eyeBlinkRight": 0.0})
	assert_eq(face[&"eyeBlinkRight"], 1.0, "your left eye shuts the head's right, across from it")
	assert_eq(face[&"eyeBlinkLeft"], 0.0)
	mimic.mirror = false
	face = mimic.map_face({"eyeBlinkLeft": 0.9, "eyeBlinkRight": 0.0})
	assert_eq(face[&"eyeBlinkLeft"], 1.0, "unmirrored, left is left")


func test_a_blink_counts_from_its_thresholds() -> void:
	assert_eq(mimic.map_face({"eyeBlinkLeft": 0.15})[&"eyeBlinkRight"], 0.0, "below blink_open is open")
	assert_almost_eq(mimic.map_face({"eyeBlinkLeft": 0.35})[&"eyeBlinkRight"], 0.5, 0.001, "halfway is half shut")


func test_the_mouth_follows_with_its_gains() -> void:
	var face: Dictionary[StringName, float] = mimic.map_face({
		"jawOpen": 0.25, "mouthSmileLeft": 0.4, "mouthSmileRight": 0.6, "mouthFunnel": 0.2, "mouthPucker": 0.3})
	assert_almost_eq(face[&"jawOpen"], 0.4, 0.001)
	assert_almost_eq(face[&"mouthSmile"], 0.7, 0.001, "both sides averaged, then the gain")
	assert_almost_eq(face[&"viseme_O"], 0.3, 0.001)
	assert_almost_eq(face[&"mouthPucker"], 0.3, 0.001)
	assert_eq(mimic.map_face({"jawOpen": 0.9})[&"jawOpen"], 1.0, "never past fully open")


func test_every_key_it_sets_is_one_the_head_moves() -> void:
	for shape: StringName in mimic.map_face({}):
		assert_true(shape in TalkingHead.SHAPES, "%s is a head key" % shape)


func test_the_microphone_opens_the_jaw_by_loudness() -> void:
	assert_eq(mimic.voice_level(0.0), 0.0, "silence")
	assert_almost_eq(mimic.voice_level(0.01), 1.0 / 3.0, 0.01, "-40 dB is a third of the way from -50 to -20")
	assert_eq(mimic.voice_level(0.5), 1.0, "loud")


func test_outside_the_web_it_says_so() -> void:
	watch_signals(mimic)
	mimic.start(true, true)
	assert_signal_emitted_with_parameters(mimic, "status_changed", ["unsupported", "unsupported"])
	assert_false(mimic.running)


func test_the_head_follows_a_tracked_face() -> void:
	talker.track({&"jawOpen": 0.8} as Dictionary[StringName, float])
	assert_true(talker.is_tracking())
	talker.mood = 1.0
	var target: Dictionary[StringName, float] = talker.tracked_weights()
	assert_eq(target[&"jawOpen"], 0.8)
	assert_false(target.has(&"mouthSmile"), "the face replaces the mood")
	talker.hold = &"eyeBlinkLeft"
	assert_eq(talker.tracked_weights()[&"eyeBlinkLeft"], 1.0, "a held shape still goes on top")


func test_tracking_lapses_when_faces_stop_coming() -> void:
	talker.track({&"jawOpen": 0.8} as Dictionary[StringName, float])
	talker.tracked_age = talker.track_timeout + 0.01
	assert_false(talker.is_tracking())


func test_a_tracked_face_blinks_for_itself() -> void:
	talker.find_face_in(autofree((load("res://addons/talking_heads/assets/demo_head.glb") as PackedScene).instantiate()))
	talker.until_blink = 0.0
	talker.track({&"jawOpen": 0.0} as Dictionary[StringName, float])
	talker._process(0.02)
	assert_eq(talker.blink_time, -1.0, "no blink of its own while it follows a face")


func test_the_voice_streams_so_the_analyzer_hears_it_on_the_web() -> void:
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	var other: TalkingHead = TalkingHead.new()
	other.listen_bus = &""
	other.voice = player
	other.add_child(player)
	add_child_autofree(other)
	assert_eq(player.playback_type, AudioServer.PLAYBACK_TYPE_STREAM)


func test_the_voice_is_put_on_the_listen_bus() -> void:
	# A web export can start a scene's voice on Master whatever bus the scene names
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	var other: TalkingHead = TalkingHead.new()
	other.listen_bus = &"TalkingHeadsVoiceTest"
	other.voice = player
	other.add_child(player)
	add_child_autofree(other)
	assert_eq(player.bus, &"TalkingHeadsVoiceTest")
	AudioServer.remove_bus(AudioServer.get_bus_index(&"TalkingHeadsVoiceTest"))
