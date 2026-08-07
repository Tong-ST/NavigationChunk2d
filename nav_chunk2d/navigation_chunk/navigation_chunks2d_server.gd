@tool
class_name NavigationChunk2dServer
extends Node2D

static var instance: NavigationChunk2dServer = null
static var dirty_chunks: Dictionary = {}

@export_category("Editor Preview")
## Toggle inside the editor only, To rebake at runtime use NavigationChunk2dServer.notify_change(obj_global_position) to rebake at correct chunk.
@export var bake_preview: bool = true

@export_category("Chunk Setup")
## The absolute width and height size of each chunk grid partition in pixels.
@export var chunk_size_px: Vector2 = Vector2(1024, 1024):
	set(v): chunk_size_px = v; _queue_editor_rebuild()
## Total number of procedural chunk sectors to generate horizontally along the X axis.
@export var world_width_chunks: int = 2:
	set(v): world_width_chunks = v; _queue_editor_rebuild()
## Total number of procedural chunk sectors to generate vertically along the Y axis.
@export var world_height_chunks: int = 2:
	set(v): world_height_chunks = v; _queue_editor_rebuild()
## Pixel range near chunk margins. Objects built within this boundary trigger multi-chunk bakes.
@export var edge_threshold: float = 32.0
## Pixel padding bled outside chunk rects to overlap mesh borders, allowing seamless edge welding.
@export var chunk_overlap_bleed: float = 12.0:
	set(v): chunk_overlap_bleed = v; _queue_editor_rebuild()

@export_category("Nav Polygon Setup")
@export var nav_partition_type := NavigationPolygon.SAMPLE_PARTITION_CONVEX_PARTITION:
	set(v): nav_partition_type = v; _queue_editor_rebuild()
@export var nav_parsed_geo_type := NavigationPolygon.PARSED_GEOMETRY_BOTH:
	set(v): nav_parsed_geo_type = v; _queue_editor_rebuild()
@export var nav_source_geo_mode := NavigationPolygon.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN:
	set(v): nav_source_geo_mode = v; _queue_editor_rebuild()
## Optional subtree root used for source-geometry parsing. Leave empty to parse from current scene root.
@export var nav_parse_scope_root: NodePath
## Using with Source geometry by group mode, e.g. create new global Groups name "nav_obstacles" and add node you want to bake with this nav to that groups.
@export var nav_source_group_name: StringName = &"nav_obstacles":
	set(v): nav_source_group_name = v; _queue_editor_rebuild()
## Cell voxel size in pixels.
@export var nav_cell_size: float = 4.0:
	set(v): nav_cell_size = v; _queue_editor_rebuild()
## Minimum clearance radius padding added around walls to keep moving agents from clipping corners.
@export var nav_agent_radius: float = 10.0:
	set(v): nav_agent_radius = v; _queue_editor_rebuild()
## The specific 2D Physics Layer mask layer the background thread scans to collect shapes.
@export_flags_2d_physics var nav_collision_layer_mask = 1:
	set(v): nav_collision_layer_mask = v; _queue_editor_rebuild()

@export_category("Nav Setup")
## Master toggle determining whether the generated navigation map segments are active.
@export var enable: bool = true:
	set(v): enable = v; _queue_editor_rebuild()
## Enables low-level edge connectivity stitching parameters between adjacent chunk polygons.
@export var use_edge_connections: bool = false:
	set(v): use_edge_connections = v; _queue_editor_rebuild()
## The specific navigation layer bitmask bit used to identify path paths for matching agents.
@export_flags_2d_navigation var nav_layer_mark = 1:
	set(v): nav_layer_mark = v; _queue_editor_rebuild()
## Extra computational penalty path weight costs applied when an agent enters these chunks.
@export var enter_cost: float = 0.0:
	set(v): enter_cost = v; _queue_editor_rebuild()
## Baseline multiplier value tracking how expensive it is for pathfinders to cross this zone space.
@export var travel_cost: float = 1.0:
	set(v): travel_cost = v; _queue_editor_rebuild()

@export_category("Mics. Setup")
## Cooldown delay (in seconds) used to bundle rapid clicks or dragging actions into single bake.
@export var bake_debounce_delay: float = 0.2
## Number of physics frames to forcefully rest/wait before cooking subsequent queued chunks on near edge updates to reduce process frame when update multiple chunk at one.
@export var edge_baking_delay: int = 15

@export_category("Debug Visual")
## Draw baked chunk polygons in editor viewport.
@export var debug_visual_in_editor: bool = true:
	set(v):
		debug_visual_in_editor = v
		queue_redraw()
## Draw baked chunk polygons while game is running. Keep disabled for zero runtime debug overhead.
@export var debug_visual_in_game: bool = false:
	set(v):
		debug_visual_in_game = v
		queue_redraw()
@export var debug_fill_color: Color = Color(0.2, 0.8, 1.0, 0.15):
	set(v):
		debug_fill_color = v
		queue_redraw()
@export var debug_outline_color: Color = Color(0.1, 0.6, 1.0, 0.9):
	set(v):
		debug_outline_color = v
		queue_redraw()
@export var debug_outline_width: float = 1.5:
	set(v):
		debug_outline_width = maxf(v, 0.1)
		queue_redraw()

var chunk_lookup: Dictionary = {}
var baking_queue: Array[String] = []
var debounce_deadline_msec: Dictionary = {}
var is_queue_processing: bool = false
var chunk_last_request_time: Dictionary = {}
var chunk_last_bake_start_time: Dictionary = {}
var next_bake_allowed_msec: int = 0


static func notify_change(world_position: Vector2) -> void:
	if is_instance_valid(instance):
		instance._handle_world_change(world_position)
	else:
		printerr("NavigationChunk2dServer Addon Error: notify_change() invoked, but no active instance found in the active Scene Tree!")


static func is_agent_in_baking_chunk(agent_position: Vector2, path_timestamp: float) -> bool:
	if not is_instance_valid(instance):
		return false

	var chunk_size: Vector2 = instance.chunk_size_px
	var my_chunk_x := floori(agent_position.x / chunk_size.x)
	var my_chunk_y := floori(agent_position.y / chunk_size.y)
	var chunk_key := "%d_%d" % [my_chunk_x, my_chunk_y]

	if dirty_chunks.has(chunk_key):
		var chunk_last_bake_time: float = dirty_chunks[chunk_key]
		return chunk_last_bake_time > path_timestamp

	return false


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	_cleanup_regions()
	if instance == self:
		instance = null


func _ready() -> void:
	set_process(true)
	if not Engine.is_editor_hint():
		await get_tree().process_frame

	_rebuild_chunks_layout()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return

	var now := Time.get_ticks_msec()
	if not debounce_deadline_msec.is_empty():
		for chunk_key in debounce_deadline_msec.keys():
			var deadline: int = debounce_deadline_msec[chunk_key]
			if now >= deadline:
				debounce_deadline_msec.erase(chunk_key)
				_enqueue_chunk_for_bake(chunk_key)

	_process_next_bake_in_queue()


func _rebuild_chunks_layout() -> void:
	_cleanup_regions()

	chunk_lookup.clear()
	baking_queue.clear()
	debounce_deadline_msec.clear()
	is_queue_processing = false
	next_bake_allowed_msec = 0

	for x in range(world_width_chunks):
		for y in range(world_height_chunks):
			_create_and_initialize_chunk(x, y)

	_process_next_bake_in_queue()
	queue_redraw()


func _cleanup_regions() -> void:
	for chunk_data in chunk_lookup.values():
		var region_rid: RID = chunk_data.get("region_rid", RID())
		if region_rid.is_valid():
			NavigationServer2D.free_rid(region_rid)


func _create_and_initialize_chunk(chunk_x: int, chunk_y: int) -> void:
	var region_rid := NavigationServer2D.region_create()
	NavigationServer2D.region_set_map(region_rid, get_world_2d().navigation_map)

	var nav_poly := NavigationPolygon.new()
	var chunk_origin := Vector2(chunk_x * chunk_size_px.x, chunk_y * chunk_size_px.y)
	var expanded_rect := Rect2(chunk_origin, chunk_size_px).grow(chunk_overlap_bleed)

	NavigationServer2D.region_set_navigation_layers(region_rid, nav_layer_mark)
	NavigationServer2D.region_set_use_edge_connections(region_rid, use_edge_connections)
	NavigationServer2D.region_set_enabled(region_rid, enable)
	NavigationServer2D.region_set_enter_cost(region_rid, enter_cost)
	NavigationServer2D.region_set_travel_cost(region_rid, travel_cost)

	nav_poly.sample_partition_type = nav_partition_type
	nav_poly.source_geometry_mode = nav_source_geo_mode
	nav_poly.source_geometry_group_name = nav_source_group_name
	nav_poly.parsed_geometry_type = nav_parsed_geo_type
	nav_poly.baking_rect = expanded_rect
	nav_poly.cell_size = nav_cell_size
	nav_poly.agent_radius = nav_agent_radius
	nav_poly.border_size = chunk_overlap_bleed
	nav_poly.parsed_collision_mask = nav_collision_layer_mask

	var outline := PackedVector2Array([
		Vector2(expanded_rect.position.x, expanded_rect.position.y),
		Vector2(expanded_rect.position.x + expanded_rect.size.x, expanded_rect.position.y),
		Vector2(expanded_rect.position.x + expanded_rect.size.x, expanded_rect.position.y + expanded_rect.size.y),
		Vector2(expanded_rect.position.x, expanded_rect.position.y + expanded_rect.size.y)
	])

	nav_poly.add_outline(outline)
	NavigationServer2D.region_set_navigation_polygon(region_rid, nav_poly)

	var key := "%d_%d" % [chunk_x, chunk_y]
	chunk_lookup[key] = {
		"region_rid": region_rid,
		"nav_poly": nav_poly,
		"source_data": NavigationMeshSourceGeometryData2D.new(),
		"is_baking": false
	}

	chunk_last_request_time[key] = Time.get_ticks_msec()
	chunk_last_bake_start_time[key] = Time.get_ticks_msec()
	_enqueue_chunk_for_bake(key)


func _handle_world_change(change_world_pos: Vector2) -> void:
	var chunk_x := floori(change_world_pos.x / chunk_size_px.x)
	var chunk_y := floori(change_world_pos.y / chunk_size_px.y)

	var chunks_to_bake: Array[Vector2i] = [Vector2i(chunk_x, chunk_y)]

	@warning_ignore("narrowing_conversion")
	var local_x := posmod(change_world_pos.x, chunk_size_px.x)
	@warning_ignore("narrowing_conversion")
	var local_y := posmod(change_world_pos.y, chunk_size_px.y)

	if local_x < edge_threshold:
		chunks_to_bake.append(Vector2i(chunk_x - 1, chunk_y))
	elif local_x > (chunk_size_px.x - edge_threshold):
		chunks_to_bake.append(Vector2i(chunk_x + 1, chunk_y))

	if local_y < edge_threshold:
		chunks_to_bake.append(Vector2i(chunk_x, chunk_y - 1))
	elif local_y > (chunk_size_px.y - edge_threshold):
		chunks_to_bake.append(Vector2i(chunk_x, chunk_y + 1))

	if local_x < edge_threshold and local_y < edge_threshold:
		chunks_to_bake.append(Vector2i(chunk_x - 1, chunk_y - 1))
	elif local_x > (chunk_size_px.x - edge_threshold) and local_y < edge_threshold:
		chunks_to_bake.append(Vector2i(chunk_x + 1, chunk_y - 1))
	elif local_x < edge_threshold and local_y > (chunk_size_px.y - edge_threshold):
		chunks_to_bake.append(Vector2i(chunk_x - 1, chunk_y + 1))
	elif local_x > (chunk_size_px.x - edge_threshold) and local_y > (chunk_size_px.y - edge_threshold):
		chunks_to_bake.append(Vector2i(chunk_x + 1, chunk_y + 1))

	for coord in chunks_to_bake:
		var key := "%d_%d" % [coord.x, coord.y]
		if chunk_lookup.has(key):
			chunk_last_request_time[key] = Time.get_ticks_msec()
			_request_debounced_bake(key)


func _request_debounced_bake(chunk_key: String) -> void:
	if Engine.is_editor_hint():
		_enqueue_chunk_for_bake(chunk_key)
		_process_next_bake_in_queue()
		return

	debounce_deadline_msec[chunk_key] = Time.get_ticks_msec() + int(bake_debounce_delay * 1000.0)


func _enqueue_chunk_for_bake(chunk_key: String) -> void:
	if not baking_queue.has(chunk_key):
		baking_queue.append(chunk_key)


func _process_next_bake_in_queue() -> void:
	if baking_queue.is_empty() or is_queue_processing:
		return

	var now := Time.get_ticks_msec()
	if now < next_bake_allowed_msec:
		return

	var chunk_key := baking_queue[0]
	if not chunk_lookup.has(chunk_key):
		baking_queue.remove_at(0)
		call_deferred("_process_next_bake_in_queue")
		return

	var chunk_data: Dictionary = chunk_lookup[chunk_key]
	if chunk_data.get("is_baking", false):
		return

	chunk_last_bake_start_time[chunk_key] = now
	chunk_data["is_baking"] = true
	chunk_lookup[chunk_key] = chunk_data
	is_queue_processing = true

	_start_chunk_parse(chunk_key)


func _start_chunk_parse(chunk_key: String) -> void:
	if not chunk_lookup.has(chunk_key):
		_on_chunk_bake_completed(chunk_key)
		return

	var chunk_data: Dictionary = chunk_lookup[chunk_key]
	var nav_poly := chunk_data["nav_poly"] as NavigationPolygon
	var source_data := chunk_data["source_data"] as NavigationMeshSourceGeometryData2D
	source_data.clear()

	var parse_root := _resolve_parse_root()

	NavigationServer2D.parse_source_geometry_data(nav_poly, source_data, parse_root, Callable(self, "_on_chunk_parse_finished").bind(chunk_key))


func _on_chunk_parse_finished(chunk_key: String) -> void:
	if not chunk_lookup.has(chunk_key):
		_on_chunk_bake_completed(chunk_key)
		return

	var chunk_data: Dictionary = chunk_lookup[chunk_key]
	NavigationServer2D.bake_from_source_geometry_data_async(
		chunk_data["nav_poly"],
		chunk_data["source_data"],
		Callable(self, "_on_chunk_bake_completed").bind(chunk_key)
	)


func _on_chunk_bake_completed(chunk_key: String) -> void:
	var now := Time.get_ticks_msec()

	if not baking_queue.is_empty() and baking_queue[0] == chunk_key:
		baking_queue.remove_at(0)
	else:
		baking_queue.erase(chunk_key)

	if chunk_lookup.has(chunk_key):
		var chunk_data: Dictionary = chunk_lookup[chunk_key]
		var region_rid: RID = chunk_data["region_rid"]
		if region_rid.is_valid():
			NavigationServer2D.region_set_navigation_polygon(region_rid, chunk_data["nav_poly"])

		chunk_data["is_baking"] = false
		chunk_lookup[chunk_key] = chunk_data

	is_queue_processing = false
	dirty_chunks[chunk_key] = now

	var last_req: float = chunk_last_request_time.get(chunk_key, 0.0)
	var bake_start: float = chunk_last_bake_start_time.get(chunk_key, 0.0)

	if last_req > bake_start:
		_enqueue_chunk_for_bake(chunk_key)

	var physics_fps := float(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60.0))
	if edge_baking_delay > 0 and physics_fps > 0.0:
		next_bake_allowed_msec = now + int((float(edge_baking_delay) / physics_fps) * 1000.0)
	else:
		next_bake_allowed_msec = now

	queue_redraw()
	call_deferred("_process_next_bake_in_queue")


func _draw() -> void:
	if not _is_debug_visual_active():
		return

	for chunk_data in chunk_lookup.values():
		var nav_poly := chunk_data.get("nav_poly") as NavigationPolygon
		if nav_poly == null:
			continue

		var vertices: PackedVector2Array = nav_poly.vertices
		var polygon_count := nav_poly.get_polygon_count()
		for polygon_idx in range(polygon_count):
			var polygon_indices: PackedInt32Array = nav_poly.get_polygon(polygon_idx)
			if polygon_indices.size() < 3:
				continue

			var local_polygon := PackedVector2Array()
			for vertex_index in polygon_indices:
				if vertex_index >= 0 and vertex_index < vertices.size():
					local_polygon.append(to_local(vertices[vertex_index]))

			if local_polygon.size() < 3:
				continue

			draw_colored_polygon(local_polygon, debug_fill_color)
			var border := local_polygon.duplicate()
			border.append(local_polygon[0])
			draw_polyline(border, debug_outline_color, debug_outline_width, true)


func _is_debug_visual_active() -> bool:
	return debug_visual_in_editor if Engine.is_editor_hint() else debug_visual_in_game


func _resolve_parse_root() -> Node:
	if not nav_parse_scope_root.is_empty():
		var scoped_root := get_node_or_null(nav_parse_scope_root)
		if scoped_root != null:
			return scoped_root

	if is_instance_valid(get_tree().current_scene):
		return get_tree().current_scene

	return get_tree().root


func _queue_editor_rebuild() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if bake_preview:
		call_deferred("_rebuild_chunks_layout")
	else:
		queue_redraw()
