extends Node3D
## The Talking Heads demo: a head that says a line with its mouth shapes, babbles by loudness, smiles, frowns,
## blinks and holds any one shape, and in the web build copies the person's face from the webcam and their voice
## from the microphone. Its voice is a beeping hum made here from the cues, so the demo needs no
## recording; a game says real lines the same way.

## Rhubarb Lip Sync's cues for the line, in the TSV it writes: a time in seconds, a tab, a mouth shape.
const LINE_CUES: String = "0.00\tX\n0.10\tC\n0.24\tH\n0.34\tE\n0.52\tF\n0.64\tX\n0.82\tC\n0.96\tB\n1.06\tA\n1.16\tC\n1.30\tB\n1.42\tD\n1.58\tH\n1.68\tB\n1.82\tC\n1.94\tB\n2.06\tH\n2.16\tC\n2.32\tD\n2.48\tB\n2.62\tX\n2.80\tX\n"
## How loud the made-up voice is for each of Rhubarb's mouth shapes.
const LOUDNESS: Dictionary[String, float] = {"A": 0.15, "B": 0.35, "C": 0.7, "D": 0.9, "E": 0.7, "F": 0.5, "G": 0.3, "H": 0.5, "X": 0.0}
const RATE: int = 22050 ## Samples per second of the made-up voice.

@export var head: TalkingHead ## The head being shown off.
@export var mood_label: Label ## Shows the mood slider's value.
@export var hold_picker: OptionButton ## Lists every shape to hold.
@export var mimic: TalkingHeadMimic ## Copies the person at the computer.
@export var webcam: CheckButton ## Copies the face from the webcam.
@export var microphone: CheckButton ## Copies the voice from the microphone.
@export var mimic_status: Label ## Says what the webcam and microphone are doing.


var _turn: Quaternion = Quaternion.IDENTITY
var _look: Vector2 = Vector2.ZERO
var _pose_age: float = INF
var _pupils: Dictionary[Node3D, Vector3] = {}


func _on_face_pose(rotation: Quaternion, eyes: Vector2) -> void:
	_pose_age = 0.0
	_turn = rotation
	_look = eyes


func _process(delta: float) -> void:
	_pose_age += delta
	if _pose_age >= head.track_timeout or mimic.camera != "on":
		_turn = Quaternion.IDENTITY
		_look = head.gaze
	var step: float = 1.0 - exp(-14.0 * delta)
	$Head.quaternion = $Head.quaternion.slerp(_turn, step)
	for pupil: Node3D in _pupils:
		# Follow the curved eyeball and pull back under a closing lid.
		var key: StringName = &"eyeBlinkLeft" if _pupils[pupil].x > 0.0 else &"eyeBlinkRight"
		var blink: float = maxf(head.blink_amount(), head.weights.get(key, 0.0))
		var gaze: Vector2 = _look * (1.0 - blink)
		var shift: Vector3 = Vector3(.019 * gaze.x, .018 * gaze.y, -.006 * gaze.length_squared() - .006 * blink)
		pupil.position = pupil.position.lerp(_pupils[pupil] + shift, step)


## Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# The compatibility renderer has no Forward+ tonemapping.
	if OS.has_feature("web"):
		$Sun.light_energy = .65
		$WorldEnvironment.environment.ambient_light_energy = .52
	mimic.face_pose.connect(_on_face_pose)
	for pupil: Node3D in $Head.find_children("Pupil*", "MeshInstance3D", false, false):
		_pupils[pupil] = pupil.position
	if OS.has_feature("pc") and mimic.python.is_empty():
		mimic.python = "python3.11.exe" if OS.has_feature("windows") else "python3"
	# List every shape the head can hold
	hold_picker.clear()
	hold_picker.add_item("Nothing")
	for shape: StringName in TalkingHead.SHAPES + TalkingHead.EXTRA:
		if not head.has_shape(shape) or shape == &"tongueStraight":
			continue
		hold_picker.add_item(shape)


## Says the line with its cues: the mouth makes Rhubarb's shapes in time with the voice.
func _on_say_pressed() -> void:
	head.say(voice_for(LINE_CUES), LINE_CUES)


## Babbles with no cues: the jaw follows how loud the voice is.
func _on_babble_pressed() -> void:
	head.say(babble(2.5))


## Blinks now.
func _on_blink_pressed() -> void:
	head.blink()


## Smiles above zero, frowns below.
func _on_mood_value_changed(value: float) -> void:
	head.mood = value
	mood_label.text = "Mood %+.1f" % value


## Holds the picked shape, or nothing.
func _on_hold_item_selected(index: int) -> void:
	head.hold = &"" if index == 0 else StringName(hold_picker.get_item_text(index))


## Turns copying the person on or off to match the two switches. It is a click, which a browser needs before it
## will ask for the camera or microphone.
func _on_copy_toggled(_on: bool) -> void:
	mimic.stop()
	if webcam.button_pressed or microphone.button_pressed:
		mimic.start(webcam.button_pressed, microphone.button_pressed)


## Says what the webcam and microphone are doing.
func _on_mimic_status_changed(camera: String, microphone_state: String) -> void:
	if camera == "unsupported" or microphone_state == "unsupported":
		mimic_status.text = "The webcam and microphone work in the web build of this demo."
		return
	var says: Dictionary[String, String] = {"off": "off", "starting": "starting...", "on": "on", "denied": "not allowed", "error": "not available"}
	mimic_status.text = "Webcam %s, microphone %s." % [says.get(camera, camera), says.get(microphone_state, microphone_state)]


## A hum that rises and falls with the line's cues, loudest on the open shapes and silent at rest.
static func voice_for(cues: String) -> AudioStreamWAV:
	var times: PackedFloat64Array = []
	var levels: PackedFloat32Array = []
	for line: String in cues.split("\n", false):
		var parts: PackedStringArray = line.split("\t")
		times.append(parts[0].to_float())
		levels.append(LOUDNESS.get(parts[1], 0.0))
	var length: float = times[times.size() - 1]
	var samples: PackedFloat32Array = []
	samples.resize(int(length * RATE))
	var level: float = 0.0
	for i: int in samples.size():
		var t: float = float(i) / RATE
		# Ease toward the loudness of the cue playing now, so syllables swell rather than click
		var cue: int = times.bsearch(t, false) - 1
		level = lerpf(level, levels[maxi(cue, 0)], 0.004)
		# A voice-like buzz: a low pitch that wanders, with a few harmonics
		var pitch: float = 190.0 + 25.0 * sin(TAU * 1.3 * t) + 8.0 * cue
		var buzz: float = sin(TAU * pitch * t) + 0.5 * sin(TAU * pitch * 2.0 * t) + 0.25 * sin(TAU * pitch * 3.0 * t)
		samples[i] = buzz * 0.45 * level
	return to_wav(samples)


## Babble with no cues: syllables of random loudness and pitch with gaps between.
static func babble(seconds: float) -> AudioStreamWAV:
	var noise: RandomNumberGenerator = RandomNumberGenerator.new()
	noise.seed = 7
	var samples: PackedFloat32Array = []
	samples.resize(int(seconds * RATE))
	var at: int = 0
	while at < samples.size():
		# One syllable, then a short gap
		var syllable: int = int(noise.randf_range(0.09, 0.22) * RATE)
		var loud: float = noise.randf_range(0.3, 1.0)
		var pitch: float = noise.randf_range(170.0, 260.0)
		for i: int in mini(syllable, samples.size() - at):
			var t: float = float(i) / RATE
			var envelope: float = sin(PI * float(i) / syllable)
			samples[at + i] = (sin(TAU * pitch * t) + 0.5 * sin(TAU * pitch * 2.0 * t)) * 0.45 * loud * envelope
		at += syllable + int(noise.randf_range(0.03, 0.12) * RATE)
	return to_wav(samples)


## Packs samples from -1 to 1 into a 16-bit mono WAV stream.
static func to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes: PackedByteArray = []
	bytes.resize(samples.size() * 2)
	for i: int in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = bytes
	return wav
