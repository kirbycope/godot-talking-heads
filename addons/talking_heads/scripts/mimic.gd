@icon("res://addons/talking_heads/assets/talking_head.svg")
class_name TalkingHeadMimic
extends Node
## Makes a TalkingHead copy the person at the computer, in a web export: their face from the webcam (mouth,
## smile, frown, pucker and blinks) and, when the camera is off or finds no face, their voice's loudness from the
## microphone opening the jaw.
##
## The browser does the work. Google's MediaPipe Face Landmarker (Apache 2.0, loaded from jsDelivr when the
## camera starts) reads the face from each camera frame as blendshape scores, and Web Audio measures the
## microphone. Nothing is recorded or sent anywhere; the camera and microphone stay in the page. Browsers only
## allow them on a secure page (HTTPS, or localhost) and ask the person first, and start() has to be called
## from a click or key press for that to work. Outside a web export start() only reports that it is unsupported.

## Emitted when the camera's or the microphone's state changes: "off", "starting", "on", "denied" (the person
## said no), "error", or "unsupported" (not a web export).
signal status_changed(camera: String, microphone: String)

## The MediaPipe release the page loads, and the face model it runs.
const LIBRARY: String = "https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@1.2.3"
const MODEL: String = "https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task"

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

## The page's side: asks for the camera and microphone, runs the face model on each frame, measures the
## microphone, and keeps the latest of each for read() to hand to Godot as JSON.
const PAGE_SCRIPT: String = """
window.talkingHeadsMimic = window.talkingHeadsMimic || (function () {
	const state = { camera: 'off', microphone: 'off', face: null, level: 0, error: '' };
	let landmarker = null, video = null, cameraStream = null, micStream = null, audio = null, analyser = null, samples = null, lastTime = -1;
	function failed(what, e) {
		state[what] = (e && e.name === 'NotAllowedError') ? 'denied' : 'error';
		state.error = String(e);
	}
	async function startCamera(library, model) {
		state.camera = 'starting';
		try {
			cameraStream = await navigator.mediaDevices.getUserMedia({ video: { width: 640, height: 480 } });
			video = document.createElement('video');
			video.playsInline = true;
			video.muted = true;
			video.srcObject = cameraStream;
			await video.play();
			if (!landmarker) {
				const vision = await import(library + '/vision_bundle.mjs');
				const files = await vision.FilesetResolver.forVisionTasks(library + '/wasm');
				landmarker = await vision.FaceLandmarker.createFromOptions(files, {
					baseOptions: { modelAssetPath: model, delegate: 'GPU' },
					runningMode: 'VIDEO', numFaces: 1, outputFaceBlendshapes: true,
				});
			}
			state.camera = 'on';
			requestAnimationFrame(watch);
		} catch (e) { failed('camera', e); }
	}
	function watch() {
		if (state.camera !== 'on') return;
		if (video.readyState >= 2 && video.currentTime !== lastTime) {
			lastTime = video.currentTime;
			const result = landmarker.detectForVideo(video, performance.now());
			if (result.faceBlendshapes && result.faceBlendshapes.length) {
				const face = {};
				for (const c of result.faceBlendshapes[0].categories) face[c.categoryName] = c.score;
				state.face = face;
			} else {
				state.face = null;
			}
		}
		requestAnimationFrame(watch);
	}
	async function startMicrophone() {
		state.microphone = 'starting';
		try {
			micStream = await navigator.mediaDevices.getUserMedia({ audio: true });
			audio = new AudioContext();
			analyser = audio.createAnalyser();
			analyser.fftSize = 1024;
			samples = new Float32Array(analyser.fftSize);
			audio.createMediaStreamSource(micStream).connect(analyser);
			state.microphone = 'on';
		} catch (e) { failed('microphone', e); }
	}
	return {
		start(useCamera, useMicrophone, library, model) {
			if (useCamera && state.camera !== 'on' && state.camera !== 'starting') startCamera(library, model);
			if (useMicrophone && state.microphone !== 'on' && state.microphone !== 'starting') startMicrophone();
		},
		stop() {
			for (const s of [cameraStream, micStream]) if (s) s.getTracks().forEach(t => t.stop());
			if (audio) audio.close();
			cameraStream = micStream = audio = analyser = null;
			state.camera = 'off'; state.microphone = 'off'; state.face = null; state.level = 0;
		},
		read() {
			if (analyser) {
				analyser.getFloatTimeDomainData(samples);
				let sum = 0;
				for (const v of samples) sum += v * v;
				state.level = Math.sqrt(sum / samples.length);
			}
			return JSON.stringify(state);
		},
	};
})();
"""


## Called each frame. Reads the page and gives the head the person's face, or their voice's loudness.
func _process(_delta: float) -> void:
	# Check there is anything to read
	if not running or not OS.has_feature("web"):
		return
	var text: Variant = JavaScriptBridge.eval("window.talkingHeadsMimic ? window.talkingHeadsMimic.read() : ''", true)
	if typeof(text) != TYPE_STRING or (text as String).is_empty():
		return
	var state: Variant = JSON.parse_string(text)
	if typeof(state) != TYPE_DICTIONARY:
		return
	_set_status(String(state.get("camera", "off")), String(state.get("microphone", "off")))
	# Check there is a head to move
	if not is_instance_valid(head):
		return
	var face: Variant = state.get("face")
	if typeof(face) == TYPE_DICTIONARY:
		head.track(map_face(face))
	elif microphone == "on":
		head.track({&"jawOpen": voice_level(float(state.get("level", 0.0)))})


## Asks the browser for the camera, the microphone or both, and starts copying. Call it from a click or a key
## press: a browser only asks the person in answer to one.
func start(use_camera: bool, use_microphone: bool) -> void:
	# Check this is a web export, the only place the page is there to ask
	if not OS.has_feature("web"):
		_set_status("unsupported" if use_camera else camera, "unsupported" if use_microphone else microphone)
		return
	JavaScriptBridge.eval(PAGE_SCRIPT, true)
	JavaScriptBridge.eval("window.talkingHeadsMimic.start(%s, %s, %s, %s)" % [
		str(use_camera).to_lower(), str(use_microphone).to_lower(), JSON.stringify(LIBRARY), JSON.stringify(MODEL)], true)
	running = true


## Turns the camera and microphone off. The head goes back to its own voice and blinking.
func stop() -> void:
	running = false
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.talkingHeadsMimic && window.talkingHeadsMimic.stop()", true)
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
