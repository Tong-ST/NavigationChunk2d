@tool
extends EditorPlugin

const NAV_MAIN = "NavChunk2d"
const NAV_STRUCTURE = "NavChunkObstacle"


func _enter_tree() -> void:
	var script = preload("res://addons/nav_chunk2d/src/nav_chunk2d.gd")
	var icon = preload("res://addons/nav_chunk2d/icon.png")
	var script_structure = preload("res://addons/nav_chunk2d/src/nav_structure.gd")

	add_custom_type(NAV_MAIN, "Node2D", script, icon)
	add_custom_type(NAV_STRUCTURE, "Node2d", script_structure, icon)


func _exit_tree() -> void:
	remove_custom_type(NAV_MAIN)
	remove_custom_type(NAV_STRUCTURE)
