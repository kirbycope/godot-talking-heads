@tool
extends EditorPlugin
## Register the nodes and package the browser tracker for presets that opt in.

var capture_export: EditorExportPlugin = CaptureExport.new()


func _enter_tree() -> void:
	add_export_plugin(capture_export)
	add_custom_type("TalkingHead", "Node", preload("scripts/talking_head.gd"), null)
	add_custom_type("TalkingHeadMimic", "Node", preload("scripts/mimic.gd"), null)


func _exit_tree() -> void:
	remove_export_plugin(capture_export)
	remove_custom_type("TalkingHead")
	remove_custom_type("TalkingHeadMimic")


class CaptureExport extends EditorExportPlugin:
	# The worker loads these by URL. Files inside the PCK are invisible to the browser.
	const FILES: Array[String] = [
		"camera.js", "worker.js", "vrm-tongue.js", "mediapipe/LICENSE", "mediapipe/NOTICE",
		"mediapipe/holistic.bin", "mediapipe/vision_bundle.js",
		"mediapipe/vision_wasm_module_internal.js", "mediapipe/vision_wasm_module_internal.wasm",
	]

	func _get_name() -> String:
		return "TalkingHeadsCapture"

	func _export_begin(features: PackedStringArray, _debug: bool, path: String, _flags: int) -> void:
		if "web" not in features or "talking_heads_capture" not in features:
			return
		var folder: String = ProjectSettings.globalize_path(path).get_base_dir().path_join("capture")
		var source: String = ProjectSettings.globalize_path("res://addons/talking_heads/capture")
		var error: Error = DirAccess.make_dir_recursive_absolute(folder.path_join("mediapipe"))
		if error != OK:
			push_error("Cannot create %s: %s" % [folder, error_string(error)])
			return
		for file: String in FILES:
			error = DirAccess.copy_absolute(source.path_join(file), folder.path_join(file))
			if error != OK:
				push_error("Cannot export %s: %s" % [file, error_string(error)])
