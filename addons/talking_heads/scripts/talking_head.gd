@tool
@icon("res://addons/talking_heads/assets/talking_head.svg")
class_name TalkingHead
extends Node
## Moves a character's mouth and eyelids with its viseme, expression and blink shape keys (blend shapes, in
## Godot).
##
## It drives every MeshInstance3D under its parent that has any of those keys, so a beard, a separate mouth or
## separate eyelids move with the face. Put it beside the character's model, or anywhere under the same parent, and call
## find_face_in() when a different model is put on (it suits a node's child_entered_tree signal).
##
## It talks two ways. say() plays a recorded line on the voice player with the mouth shapes Rhubarb Lip Sync
## worked out for it, so the mouth makes the real shapes in time with the words. Anything playing on the
## listen_bus without cues opens the jaw by how loud it is, which needs no preparation but only flaps. The mood
## smiles or frowns over either, and hold keeps any one shape on; both show in the editor as well. While the
## game runs it also blinks every few seconds. track() hands it a face from elsewhere, such as a webcam (see
## TalkingHeadMimic), which it follows in place of the voice for as long as the face keeps coming.

## Rhubarb Lip Sync's mouth shapes as the visemes that look like them. X, its rest, is no shape at all.
const RHUBARB: Dictionary[String, StringName] = {
	"A": &"viseme_PP", # closed, lips pressed: P, B, M
	"B": &"viseme_kk", # slightly open, teeth together: K, S, T, EE
	"C": &"viseme_E", # open: EH, AE
	"D": &"viseme_aa", # wide open: AA
	"E": &"viseme_O", # slightly rounded: AO, ER
	"F": &"viseme_U", # puckered: UW, OW, W
	"G": &"viseme_FF", # upper teeth on the lower lip: F, V
	"H": &"viseme_nn", # tongue behind the upper teeth: a long L
	"X": &"",
}
## Every key the head moves: the Oculus/Meta viseme set (viseme_sil is the rest pose, so it is the mesh itself),
## four expressions, and a blink for each eye, the character's own left and right, under the ARKit names. A model
## needs these names on its shape keys; any it lacks are skipped.
const SHAPES: Array[StringName] = [
	&"viseme_PP", &"viseme_FF", &"viseme_TH", &"viseme_DD", &"viseme_kk", &"viseme_CH", &"viseme_SS",
	&"viseme_nn", &"viseme_RR", &"viseme_aa", &"viseme_E", &"viseme_I", &"viseme_O", &"viseme_U",
	&"jawOpen", &"mouthSmile", &"mouthFrown", &"mouthPucker", &"eyeBlinkLeft", &"eyeBlinkRight",
]
## Extra keys are optional. Original characters keep their symmetric expressions.
const EXTRA: Array[StringName] = [
	&"browInnerUp", &"browOuterUpLeft", &"browOuterUpRight", &"browDownLeft", &"browDownRight",
	&"eyeWideLeft", &"eyeWideRight", &"eyeSquintLeft", &"eyeSquintRight", &"cheekPuff",
	&"cheekSquintLeft", &"cheekSquintRight", &"noseSneerLeft", &"noseSneerRight",
	&"mouthSmileLeft", &"mouthSmileRight", &"mouthFrownLeft", &"mouthFrownRight",
	&"jawLeft", &"jawRight", &"jawForward", &"mouthPress", &"mouthRollLower",
	&"tongueOut", &"tongueLeft", &"tongueRight", &"tongueUp", &"tongueDown",
	&"tongueRollLeft", &"tongueRollRight", &"tongueLift", &"tongueStraight", &"mouthRound", &"mouthGrin",
]
const POSE: GDScript = preload("res://addons/talking_heads/scripts/pose.gd")
const EMOTES: Dictionary = {
	"happy": {"mouthSmile":.9, "cheekSquint":.8, "eyeSquint":.32, "browOuterUp":.24},
	"sad": {"mouthFrown":.85, "browInnerUp":1.0, "browDown":.25},
	"angry": {"browDown":1.0, "eyeSquint":.42, "noseSneer":.3, "mouthPress":.3},
	"surprised": {"browInnerUp":.9, "browOuterUp":1.0, "eyeWide":.8, "jawOpen":.45},
	"skeptical": {"browOuterUpLeft":1.0, "browDownRight":.7, "mouthSmileLeft":.55},
	"disgusted": {"noseSneer":1.0, "browDown":.6, "mouthFrown":.55, "eyeSquint":.34},
	"laughing": {"mouthSmile":.95, "jawOpen":.6, "cheekSquint":.9, "eyeSquint":.7},
}
## The keys a blink closes.
const BLINK_SHAPES: Array[StringName] = [&"eyeBlinkLeft", &"eyeBlinkRight"]

@export var voice: AudioStreamPlayer3D ## Plays the lines given to say(). Set it to play on the listen_bus for the loudness to work.
@export var listen_bus: StringName = &"Voice" ## Bus whose loudness opens the jaw when there are no cues. Made, with a spectrum analyzer on it, when the game starts if it is not there. Blank turns this off.
@export_range(-1.0, 1.0) var mood: float = 0.0 ## Above zero smiles, below zero frowns.
@export var hold: StringName = &"" ## A shape kept on at full strength, as well as the talking. Blank holds nothing.
@export var speed: float = 25.0 ## How quickly the mouth reaches each new shape. Higher is snappier.
@export var quiet_db: float = -45.0 ## Loudness on the listen_bus at which the jaw is shut, in decibels.
@export var loud_db: float = -12.0 ## Loudness on the listen_bus at which the jaw is as open as it goes, in decibels.
@export var track_timeout: float = 0.5 ## Seconds a face given to track() is followed after the last one arrived.
@export_group("Blinking")
@export var blinks: bool = true ## Blinks by itself while the game runs.
@export var blink_every: Vector2 = Vector2(2.0, 6.0) ## The shortest and longest wait between blinks, in seconds; each wait is picked at random between them.
@export var blink_length: float = 0.15 ## How long a blink takes, closed and open again, in seconds.

var pose: TalkingHeadPose
var expression: String = ""
var amount: float = 1.0
var gaze: Vector2 = Vector2.ZERO
var _bindings: Dictionary[int, Dictionary] = {}
var _active: Array[StringName] = []
var _dirty: Array[StringName] = []
var _previous_blink: float = 0.0
var meshes: Array[MeshInstance3D] = [] ## The meshes with the face keys.
var cue_times: PackedFloat64Array = [] ## When each mouth shape of the current line starts, in seconds.
var cue_shapes: Array[StringName] = [] ## The viseme each cue shows, empty for the rest pose.
var weights: Dictionary[StringName, float] = {} ## How far each key is applied right now.
var blink_time: float = -1.0 ## How far into a blink the eyes are, in seconds, or -1 between blinks.
var until_blink: float = 0.0 ## Seconds until the next blink starts by itself.
var tracked: Dictionary[StringName, float] = {} ## The last face given to track().
var tracked_age: float = INF ## Seconds since the last face was given to track().


## Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Pick up a face already under the same parent
	find_face_in(get_parent())
	# Check if this is the game rather than the editor, whose own buses must not be touched
	if not Engine.is_editor_hint():
		ensure_bus()
		if is_instance_valid(voice):
			# A web export plays audio as samples unless told otherwise, and effects do not run on samples, so
			# the spectrum analyzer would hear nothing. Streaming runs them on every platform.
			voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
			# And a web export can start the voice on Master even when its scene names the listen_bus, so put it
			# there now that the bus is sure to exist
			if listen_bus != &"":
				voice.bus = listen_bus
	# Wait a while before the first blink
	until_blink = randf_range(blink_every.x, blink_every.y)


## Offers the shape names for hold in the inspector, leaving it free to be blank.
func _validate_property(property: Dictionary) -> void:
	if property.name == "hold":
		property.hint = PROPERTY_HINT_ENUM_SUGGESTION
		property.hint_string = ",".join(SHAPES + EXTRA)


## Called each frame. Eases every key toward where the voice, the bus, the mood and the hold want it.
func _process(delta: float) -> void:
	# Forget meshes whose model was taken off, by index, since a freed mesh cannot be held in a typed variable
	for index: int in range(meshes.size() - 1, -1, -1):
		if not is_instance_valid(meshes[index]):
			meshes.remove_at(index)
	# Check if there is a face to move
	if meshes.is_empty():
		return
	# Work out where each key should be: a face being tracked, or else the voice
	tracked_age += delta
	var target: Dictionary[StringName, float] = tracked_weights() if is_tracking() else target_weights(line_time(), loudness())
	if not is_tracking():
		mix_expression(target)
		if is_instance_valid(pose):
			pose.look(gaze.limit_length(1.0))
	if hold.begins_with("tongue") and has_shape(&"tongueOut"):
		target[&"tongueOut"] = 1.0
		target[&"jawOpen"] = .75
	# Ease toward it at the same rate whatever the frame rate
	var step: float = 1.0 - exp(-speed * delta)
	_dirty.clear()
	for shape: StringName in _active:
		if not weights.has(shape) and not target.has(shape):
			continue
		var old: float = weights.get(shape, 0.0)
		var goal: float = clampf(target.get(shape, 0.0), 0.0, 1.0)
		if old == goal:
			continue
		weights[shape] = goal if absf(old - goal) < .0001 else lerpf(old, goal, step)
		_dirty.append(shape)
	# Blink, faster than the easing could, and only in the game, where it would not distract the editing
	if blinks and not Engine.is_editor_hint() and not is_tracking():
		until_blink -= delta
		if until_blink <= 0.0:
			blink()
	# Move a blink along
	if blink_time >= 0.0:
		blink_time += delta
		if blink_time >= blink_length:
			blink_time = -1.0
	# Show it
	apply(true)


## Plays a line on the voice player. cues is Rhubarb Lip Sync's TSV output for it; without cues the jaw follows
## the line's loudness instead, when the voice player plays on the listen_bus.
func say(line: AudioStream, cues: String = "") -> void:
	# Take the line's mouth shapes
	set_cues(cues)
	# Check if there is a voice to play it on
	if not is_instance_valid(voice):
		push_warning("TalkingHead has no voice player to say the line on")
		return
	# Play it
	voice.stream = line
	voice.play()


## Follows a face from elsewhere, such as a webcam: each key's weight from 0 to 1, by the names in SHAPES. It
## replaces the voice, the mood and the blinking (the face blinks for itself) until track_timeout passes without
## another; a held shape still goes on top.
func track(face: Dictionary[StringName, float]) -> void:
	tracked = face
	tracked_age = 0.0


## Whether a face given to track() is being followed.
func is_tracking() -> bool:
	return tracked_age < track_timeout


## Where each key should be while tracking: the tracked face, with the held shape on top.
func tracked_weights() -> Dictionary[StringName, float]:
	var target: Dictionary[StringName, float] = tracked.duplicate()
	if hold != &"":
		target[hold] = 1.0
	return target


## Blinks now, and waits a fresh while before blinking by itself again.
func blink() -> void:
	blink_time = 0.0
	until_blink = randf_range(blink_every.x, blink_every.y)


## How closed a blink has the eyes, from 0 (open, or between blinks) to 1 (shut, halfway through it).
func blink_amount() -> float:
	if blink_time < 0.0 or blink_length <= 0.0:
		return 0.0
	return sin(PI * clampf(blink_time / blink_length, 0.0, 1.0))


## Reads Rhubarb Lip Sync's TSV output: one cue per line, a time in seconds, a tab, a mouth shape letter.
func set_cues(cues: String) -> void:
	cue_times.clear()
	cue_shapes.clear()
	for line: String in cues.split("\n", false):
		var parts: PackedStringArray = line.strip_edges().split("\t")
		# Skip anything that is not a cue
		if parts.size() < 2 or not parts[0].is_valid_float():
			continue
		cue_times.append(parts[0].to_float())
		cue_shapes.append(RHUBARB.get(parts[1].strip_edges(), &""))


## The viseme the current line shows at the given time into it, empty for the rest pose.
func shape_at(time: float) -> StringName:
	# Find the last cue that has started by then
	var index: int = cue_times.bsearch(time, false) - 1
	return cue_shapes[index] if index >= 0 else &""


## How far into the line being said the voice is, in seconds, or -1 when no line with cues is playing.
func line_time() -> float:
	# Check if a line with cues is playing
	if cue_times.is_empty() or not is_instance_valid(voice) or not voice.playing:
		return -1.0
	# Count the audio already mixed but not yet heard, so the mouth is not early
	return voice.get_playback_position() + AudioServer.get_time_since_last_mix()


## How loud the listen_bus is, from 0 (quiet_db or less) to 1 (loud_db or more).
func loudness() -> float:
	var analyzer: AudioEffectSpectrumAnalyzerInstance = _analyzer()
	# Check if there is anything to listen with
	if analyzer == null:
		return 0.0
	# Take the louder channel across the range a voice speaks in
	var magnitude: Vector2 = analyzer.get_magnitude_for_frequency_range(80.0, 4000.0)
	return clampf(inverse_lerp(quiet_db, loud_db, linear_to_db(maxf(magnitude.x, magnitude.y))), 0.0, 1.0)


## Where each key should be: the cue's viseme while a line with cues plays, else the jaw open by the loudness,
## with the mood and the held shape on top.
func target_weights(time: float, level: float) -> Dictionary[StringName, float]:
	var target: Dictionary[StringName, float] = {}
	# Check if a line with cues is playing
	if time >= 0.0:
		var shape: StringName = shape_at(time)
		if shape != &"":
			target[shape] = 1.0
	else:
		target[&"jawOpen"] = level
	# Smile or frown
	if mood > 0.0:
		target[&"mouthSmile"] = mood
	elif mood < 0.0:
		target[&"mouthFrown"] = -mood
	# Keep the held shape on
	if hold != &"":
		target[hold] = 1.0
	return target


## Layer mood or a named expression over the current line. Preserve lip closures.
func mix_expression(target: Dictionary[StringName, float]) -> void:
	if mood != 0.0:
		for side: String in ["Left","Right"]:
			if mood > 0:
				target["cheekSquint"+side] = .72*mood
				target["eyeSquint"+side] = .28*mood
			else:
				target[&"browInnerUp"] = -mood
	var recipe: Dictionary = EMOTES.get(expression, {})
	for key: String in recipe:
		var value: float = clampf(recipe[key] * amount, 0.0, 1.0)
		if key == "jawOpen" and (target.has(&"viseme_PP") or target.has(&"viseme_FF")):
			continue
		if key in SHAPES or key in EXTRA:
			target[key] = maxf(target.get(key, 0.0), value)
		else:
			for side: String in ["Left","Right"]:
				target[key+side] = maxf(target.get(key+side, 0.0), value)


## Cache indices when the model changes, including partial meshes such as eyelashes.
func _bind(mesh: MeshInstance3D) -> Dictionary:
	var indices: Dictionary[StringName, int] = {}
	for index: int in mesh.get_blend_shape_count():
		var key: StringName = mesh.mesh.get_blend_shape_name(index)
		if key in SHAPES or key in EXTRA:
			indices[key] = index
			if key not in _active:
				_active.append(key)
	_bindings[mesh.get_instance_id()] = indices
	return indices


func has_shape(key: StringName) -> bool:
	return key in _active


func apply(changes_only: bool = false) -> void:
	var blink_value: float = blink_amount()
	if blink_value != _previous_blink:
		for eye: StringName in BLINK_SHAPES:
			if eye not in _dirty:
				_dirty.append(eye)
		_previous_blink = blink_value
	for slot: int in meshes.size():
		if not is_instance_valid(meshes[slot]):
			continue
		var mesh: MeshInstance3D = meshes[slot]
		var id: int = mesh.get_instance_id()
		var known: bool = _bindings.has(id)
		var indices: Dictionary = _bindings[id] if known else _bind(mesh)
		for shape: StringName in (_dirty if changes_only and known else indices.keys()):
			if not indices.has(shape):
				continue
			var value: float = weights.get(shape, 0.0)
			if shape in BLINK_SHAPES:
				value = maxf(value, blink_value)
			mesh.set_blend_shape_value(indices[shape], value)


func find_face_in(node: Node) -> void:
	var found: Array[MeshInstance3D] = find_face_meshes(node)
	if not found.is_empty():
		meshes = found
		_bindings.clear()
		_active.clear()
		weights.clear()
		for mesh: MeshInstance3D in meshes:
			_bind(mesh)
		if not Engine.is_editor_hint():
			pose = null
			var rig: Skeleton3D = meshes[0].get_node_or_null(meshes[0].skeleton) as Skeleton3D
			if is_instance_valid(rig):
				pose = rig.get_node_or_null("TalkingHeadPose") as TalkingHeadPose
				if not pose:
					pose = POSE.new()
					pose.name = "TalkingHeadPose"
					rig.add_child(pose)


## Makes the listen_bus if the project has none of that name, and gives it a spectrum analyzer if it has none,
## so the loudness can be read without editing the project's bus layout.
func ensure_bus() -> void:
	# Check if listening is wanted at all
	if listen_bus == &"":
		return
	var bus: int = AudioServer.get_bus_index(listen_bus)
	# Make the bus, sending to Master
	if bus == -1:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, listen_bus)
		AudioServer.set_bus_send(bus, &"Master")
	# Give it an analyzer
	if _analyzer() == null:
		AudioServer.add_bus_effect(bus, AudioEffectSpectrumAnalyzer.new())


## The listen_bus's first working spectrum analyzer, or null.
func _analyzer() -> AudioEffectSpectrumAnalyzerInstance:
	var bus: int = AudioServer.get_bus_index(listen_bus) if listen_bus != &"" else -1
	if bus < 0:
		return null
	for effect: int in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, effect) is AudioEffectSpectrumAnalyzer and AudioServer.is_bus_effect_enabled(bus, effect):
			return AudioServer.get_bus_effect_instance(bus, effect)
	return null


## Every mesh under root that has any of the face keys.
static func find_face_meshes(root: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	# Check there is somewhere to look
	if not is_instance_valid(root):
		return found
	var candidates: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	# The root itself may be the mesh
	if root is MeshInstance3D:
		candidates.push_front(root)
	for node: Node in candidates:
		var mesh: MeshInstance3D = node
		if mesh.mesh and (SHAPES + EXTRA).any(func(shape: StringName) -> bool: return mesh.find_blend_shape_by_name(shape) != -1):
			found.append(mesh)
	return found
