@tool
extends EditorPlugin

const NODE_NAME = "NavigationChunk2d"
const NODE_NAME_SERVER = "NavigationChunk2dServer"


func _enter_tree() -> void:
	var script = preload("res://addons/nav_chunk2d/navigation_chunk/navigation_chunks2d.gd")
	var script_server = preload("res://addons/nav_chunk2d/navigation_chunk/navigation_chunks2d_server.gd")
	var icon = preload("res://addons/nav_chunk2d/icon.png")
	
	add_custom_type(NODE_NAME, "Node2D", script, icon)
	add_custom_type(NODE_NAME_SERVER, "Node2D", script_server, icon)


func _exit_tree() -> void:
	remove_custom_type(NODE_NAME_SERVER)
	remove_custom_type(NODE_NAME)
