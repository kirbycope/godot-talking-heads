@icon("res://addons/talking_heads/assets/talking_head.svg")
class_name TalkingHeadMimic
extends Node
## Local webcam face and pose capture. Browser and desktop use the same observation format.

## Emitted when the camera's or the microphone's state changes: "off", "starting", "on", "denied" (the person
## said no), "error", or "unsupported" (not a web export).
signal status_changed(camera: String, microphone: String)

## For a standalone head without a skeleton. Rotation is relative to the first face.
signal face_pose(rotation: Quaternion, eyes: Vector2)

## Empty disables launching processes. Set this explicitly in a desktop application.
@export var python: String = ""
@export var opencv: bool = false
@export var full_body: bool = false
@export var head: TalkingHead ## The head that copies the person.
@export var mirror: bool = true ## Copies like a mirror: closing your left eye closes the head's eye on the same side of the screen, its right.
@export var jaw_gain: float = 1.6 ## How far the head's jaw opens for the person's. A webcam rarely reads a jaw as wide open.
@export var smile_gain: float = 1.4 ## How far the head smiles or frowns for the person's smile or frown.
@export var blink_open: float = 0.2 ## The camera's blink score at which an eye counts as open.
@export var blink_shut: float = 0.5 ## The camera's blink score at which an eye counts as shut.
@export var quiet_db: float = -50.0 ## Microphone loudness at which the jaw is shut, in decibels.
@export var loud_db: float = -20.0 ## Microphone loudness at which the jaw is as open as it goes, in decibels.

var camera: String = "off" ## The camera's state, as status_changed reports it.
var microphone: String = "off" ## The microphone's state, as status_changed reports it.
var running: bool = false ## Whether start() has the page reading the camera or microphone.

var _process_info: Dictionary = {}
var _partial: String = ""
var _last_read: int = 0
var _face_time: int = 0
var _neutral: Dictionary = {}
var _was_mirrored: bool = true


func _exit_tree() -> void:
	stop()


func _process(_delta: float) -> void:
	if not running:
		return
	if OS.has_feature("web"):
		var text: Variant = JavaScriptBridge.eval("JSON.stringify(window.thCapture?.read() || window.thPending || {})", true)
		if typeof(text) == TYPE_STRING:
			consume(JSON.parse_string(text))
		return
	var pipe: FileAccess = _process_info.stdio
	var chunk: PackedByteArray = pipe.get_buffer(65536)
	if not chunk.is_empty():
		_last_read = Time.get_ticks_msec()
		_partial += chunk.get_string_from_ascii()
		var end: int = _partial.rfind("\n")
		if end >= 0:
			var complete: String = _partial.left(end).strip_edges()
			_partial = _partial.substr(end + 1)
			consume(JSON.parse_string(complete.get_slice("\n", complete.count("\n"))))
	if not OS.is_process_running(_process_info.pid) or Time.get_ticks_msec() - _last_read > 45000:
		var cam: bool = camera != "off"
		var mic: bool = microphone != "off"
		stop()
		_set_status("error" if cam else "off", "error" if mic else "off")


## Accept the same compact observations on both platforms and in deterministic replays.
func consume(state: Variant) -> void:
	if not state is Dictionary or not state.has("camera"):
		return
	_set_status(state.camera, state.microphone)
	if not is_instance_valid(head):
		return
	if mirror != _was_mirrored:
		recenter()
		_was_mirrored = mirror
	if state.get("face") is Dictionary:
		_face_time = Time.get_ticks_msec()
		head.track(map_face(state.face))
		if is_instance_valid(head.pose):
			head.pose.look(gaze(state.face))
		elif state.get("head") is Array and state.head.size() == 4:
			face_pose.emit(head_orientation(state), gaze(state.face))
	elif microphone == "on" and Time.get_ticks_msec() - _face_time > 200:
		head.track({&"jawOpen": voice_level(float(state.get("level", 0.0)))})
	if is_instance_valid(head.pose):
		track_pose(state)


func recenter() -> void:
	_neutral.clear()


func gaze(scores: Dictionary) -> Vector2:
	var horizontal: float = (scores.get("eyeLookOutLeft",0.0) + scores.get("eyeLookInRight",0.0)
		- scores.get("eyeLookInLeft",0.0) - scores.get("eyeLookOutRight",0.0)) * .5
	var vertical: float = (scores.get("eyeLookUpLeft",0.0) + scores.get("eyeLookUpRight",0.0)
		- scores.get("eyeLookDownLeft",0.0) - scores.get("eyeLookDownRight",0.0)) * .5
	return Vector2(-horizontal if mirror else horizontal, vertical).limit_length(1.0)


func point(p: Array, aspect: float = 1.0) -> Vector3:
	return Vector3(-p[0] if mirror else p[0], -p[1]/aspect, -p[2])


func orientation(key: String, across: Vector3, up: Vector3) -> Quaternion:
	var x: Vector3 = (-across if mirror else across).normalized()
	var z: Vector3 = x.cross(up).normalized()
	if z.is_zero_approx():
		return Quaternion.IDENTITY
	var q: Quaternion = Basis(x,z.cross(x),z).get_rotation_quaternion()
	if not _neutral.has(key):
		_neutral[key] = q
	q = q * _neutral[key].inverse()
	var limit: float = 1.35 if key == "Head" else .8
	var angle: float = q.angle_to(Quaternion.IDENTITY)
	return q.slerp(Quaternion.IDENTITY,1.0-limit/angle) if angle > limit else q


func head_orientation(state: Dictionary) -> Quaternion:
	var aspect: float = state.aspect
	var h: Array = state.head
	return orientation("Head", point(h[1], aspect) - point(h[0], aspect), point(h[2], aspect) - point(h[3], aspect))


func track_pose(state: Dictionary) -> void:
	var body: Dictionary = state.get("body", {})
	var torso: Quaternion = Quaternion.IDENTITY
	if body.has("11") and body.has("12") and body.has("23") and body.has("24"):
		var left: Vector3 = point(body["11"])
		var right: Vector3 = point(body["12"])
		var up: Vector3 = left + right - point(body["23"]) - point(body["24"])
		torso = orientation("chest",left-right,up)
		head.pose.turn("Spine",Quaternion.IDENTITY.slerp(torso,.35))
		head.pose.turn("UpperChest",Quaternion.IDENTITY.slerp(torso,.65))
	if state.get("head") is Array and state.head.size() == 4:
		var q: Quaternion = torso.inverse() * head_orientation(state)
		head.pose.turn("Neck", Quaternion.IDENTITY.slerp(q,.35))
		head.pose.turn("Head", Quaternion.IDENTITY.slerp(q,.65))
	for side: int in 2:
		var prefix: String = "Left" if (side == 0) != mirror else "Right"
		for index: int in (4 if full_body else 2):
			var start: int = [11,13,23,25][index] + side
			if body.has(str(start)) and body.has(str(start+2)):
				var limb: String = ["UpperArm","LowerArm","UpperLeg","LowerLeg"][index]
				head.pose.aim(prefix+limb, point(body[str(start+2)])-point(body[str(start)]))


## Start only in response to an explicit camera or microphone action.
func start(use_camera: bool, use_microphone: bool) -> void:
	stop()
	if not use_camera and not use_microphone:
		return
	_set_status("starting" if use_camera else "off", "starting" if use_microphone else "off")
	if OS.has_feature("web"):
		JavaScriptBridge.eval("""
		window.thPending = {camera:'%s',microphone:'%s'};
		(()=>{const request = window.thPending;
		import('./capture/camera.js').then(module=>{
			if (window.thPending===request) window.thCapture=module.capture(%s,%s);
		}).catch(()=>{
			if (window.thPending===request) window.thPending={camera:'error',microphone:'error'};
		});
		})();
		""" % [camera, microphone, str(use_camera).to_lower(), str(use_microphone).to_lower()], true)
	else:
		if python.is_empty() or not OS.has_feature("pc"):
			_set_status("unsupported" if use_camera else "off", "unsupported" if use_microphone else "off")
			return
		var helper: String = ProjectSettings.globalize_path("res://addons/talking_heads/capture/desktop.py") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir().path_join("capture/desktop.py")
		var args: PackedStringArray = ["-u", helper]
		if use_camera:
			args.append("--camera")
		if use_microphone:
			args.append("--mic")
		elif opencv:
			args.append("--opencv")
		_process_info = OS.execute_with_pipe(python, args, false)
		if _process_info.is_empty():
			_set_status("error" if use_camera else "off", "error" if use_microphone else "off")
			return
		_last_read = Time.get_ticks_msec()
	running = true


func stop() -> void:
	running = false
	recenter()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.thPending=null; window.thCapture?.stop(); window.thCapture=null", true)
	if not _process_info.is_empty():
		if OS.is_process_running(_process_info.pid):
			OS.kill(_process_info.pid)
		_process_info.clear()
	_partial = ""
	_set_status("off", "off")


## The head's keys for a face the camera read: MediaPipe's blendshape scores, from 0 to 1, by their ARKit names.
## "Left" in them is the person's own left.
func map_face(scores: Dictionary) -> Dictionary[StringName, float]:
	var left: float = float(scores.get("eyeBlinkLeft", 0.0))
	var right: float = float(scores.get("eyeBlinkRight", 0.0))
	# Facing the person, the head's right eye is across from their left
	if mirror:
		var swap: float = left
		left = right
		right = swap
	var face: Dictionary[StringName, float] = {
		&"jawOpen": clampf(float(scores.get("jawOpen", 0.0)) * jaw_gain, 0.0, 1.0),
		&"eyeBlinkLeft": clampf(inverse_lerp(blink_open, blink_shut, left), 0.0, 1.0),
		&"eyeBlinkRight": clampf(inverse_lerp(blink_open, blink_shut, right), 0.0, 1.0),
		&"mouthSmile": clampf((float(scores.get("mouthSmileLeft", 0.0)) + float(scores.get("mouthSmileRight", 0.0))) * 0.5 * smile_gain, 0.0, 1.0),
		&"mouthFrown": clampf((float(scores.get("mouthFrownLeft", 0.0)) + float(scores.get("mouthFrownRight", 0.0))) * 0.5 * smile_gain, 0.0, 1.0),
		&"mouthPucker": clampf(float(scores.get("mouthPucker", 0.0)), 0.0, 1.0),
		&"viseme_O": clampf(float(scores.get("mouthFunnel", 0.0)) * 1.5, 0.0, 1.0),
	}
	for key: StringName in TalkingHead.EXTRA:
		var source: String = String(key)
		if mirror:
			if source.ends_with("Left"):
				source = source.trim_suffix("Left")+"Right"
			elif source.ends_with("Right"):
				source = source.trim_suffix("Right")+"Left"
		if scores.has(source):
			var gain: float = smile_gain if source.begins_with("mouthSmile") or source.begins_with("mouthFrown") else 1.0
			face[key] = clampf(scores[source]*gain, 0.0, 1.0)
	for side: String in ["Left", "Right"]:
		var squint: StringName = "eyeSquint" + side
		if face.has(squint):
			face[squint] = smoothstep(.25, .9, face[squint]) * (1.0 - face["eyeBlink" + side])
	# Preserve the symmetric fallbacks when an older model has no individual corners.
	var smile: float = face[&"mouthSmile"]
	if is_instance_valid(head) and head.has_shape(&"mouthSmileLeft"):
		face[&"mouthSmile"] = 0.0
		face[&"mouthFrown"] = 0.0
	var press: float = (scores.get("mouthPressLeft",0.0)+scores.get("mouthPressRight",0.0))*.5
	var stretch: float = (scores.get("mouthStretchLeft",0.0)+scores.get("mouthStretchRight",0.0))*.5
	if press > .05:
		face[&"viseme_PP"] = press
	if stretch > .05:
		face[&"viseme_E"] = stretch * .6
	if scores.has("lipGap"):
		# A rounded vowel also scores as a pucker. Use the opening between the
		# lips for height, instead of adding two full mouth shapes together.
		var gap: float = clampf(scores.lipGap, 0.0, 1.0)
		var rounded: float = clampf((maxf(face[&"mouthPucker"], .76 * scores.get("mouthFunnel", 0.0)) - .15) / .85, 0.0, 1.0)
		face[&"mouthPucker"] = rounded * (.80 - .25 * clampf((gap - .035) / .32, 0.0, 1.0))
		face[&"viseme_O"] = 0.0
		face[&"jawOpen"] = lerpf(face[&"jawOpen"], minf(.66, 1.12 * gap), rounded)
		face[&"mouthRound"] = face[&"jawOpen"] * rounded * .72
		face[&"mouthGrin"] = smoothstep(.39, 1.0, smile) * smoothstep(.015, .13, gap) * (1.0 - rounded)
		if stretch > .05:
			face[&"viseme_E"] *= 1.0 - rounded
	var reach: float = face.get(&"tongueOut", 0.0)
	if reach > 0.0 and is_instance_valid(head) and head.has_shape(&"tongueOut"):
		var free: float = clampf((reach - .32) / .68, 0.0, 1.0)
		var sign_x: float = -1.0 if mirror else 1.0
		face[&"tongueLift"] = minf(1.0, reach * 6.0) - reach
		face[&"tongueStraight"] = reach * (1.0 - free * free)
		var yaw: float = sign_x * scores.get("tongueYaw", 0.0)
		var roll: float = sign_x * scores.get("tongueRoll", 0.0)
		var curl: float = scores.get("tongueCurl", 0.0)
		face[&"tongueLeft"] = clampf(yaw, 0.0, 1.0) * reach * free
		face[&"tongueRight"] = clampf(-yaw, 0.0, 1.0) * reach * free
		face[&"tongueRollLeft"] = clampf(roll, 0.0, 1.0) * reach * free
		face[&"tongueRollRight"] = clampf(-roll, 0.0, 1.0) * reach * free
		face[&"tongueUp"] = clampf(curl, 0.0, 1.0) * reach * free
		face[&"tongueDown"] = clampf(-curl, 0.0, 1.0) * reach * free
		face[&"jawOpen"] = lerpf(face[&"jawOpen"], .47 + .28 * reach, minf(1.0, reach * 2.0))
		for key: StringName in [&"viseme_O", &"mouthPucker", &"viseme_E", &"viseme_PP", &"mouthRound", &"mouthGrin"]:
			face[key] = face.get(key, 0.0) * maxf(0.0, 1.0 - reach * 2.0)
	return face


## How far the jaw opens for the microphone's loudness (its root mean square, 0 to 1).
func voice_level(rms: float) -> float:
	return clampf(inverse_lerp(quiet_db, loud_db, linear_to_db(maxf(rms, 0.000001))), 0.0, 1.0)


## Records the states and says when either changes.
func _set_status(new_camera: String, new_microphone: String) -> void:
	if new_camera == camera and new_microphone == microphone:
		return
	camera = new_camera
	microphone = new_microphone
	status_changed.emit(camera, microphone)
