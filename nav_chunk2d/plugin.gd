@tool
extends EditorPlugin

const NODE_NAME = "NavChunk2d"


func _enter_tree() -> void:
	var script = preload("res://addons/nav_chunk2d/src/nav_chunk2d.gd")
	var icon = preload("res://addons/nav_chunk2d/icon.png")

	add_custom_type(NODE_NAME, "Node2D", script, icon)


func _exit_tree() -> void:
	remove_custom_type(NODE_NAME)
