class_name NavChunkStructure
extends StaticBody2D

@export var parent_node: Node2D

var parent_location := Vector2.ZERO


func _enter_tree() -> void:
	if parent_node:
		parent_location = parent_node.global_position

	add_to_group(NavChunk2d.group_name)
	NavChunk2d.notify_change(parent_location)


func _exit_tree() -> void:
	NavChunk2d.notify_change(parent_location)
