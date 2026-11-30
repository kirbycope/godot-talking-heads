@tool
extends EditorPlugin
## Talking Heads. The script registers its class name on its own; enabling the plugin only puts the node in
## the Create New Node dialog under its own name.


func _enter_tree() -> void:
	add_custom_type("TalkingHead", "Node", preload("scripts/talking_head.gd"), null)


func _exit_tree() -> void:
	remove_custom_type("TalkingHead")
