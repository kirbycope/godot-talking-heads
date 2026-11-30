@tool
extends EditorPlugin
## Talking Heads. The scripts register their class names on their own; enabling the plugin only puts the nodes in
## the Create New Node dialog under their own names.


func _enter_tree() -> void:
	add_custom_type("TalkingHead", "Node", preload("scripts/talking_head.gd"), null)
	add_custom_type("TalkingHeadMimic", "Node", preload("scripts/mimic.gd"), null)


func _exit_tree() -> void:
	remove_custom_type("TalkingHead")
	remove_custom_type("TalkingHeadMimic")
