@tool
class_name NavChunk2d
extends Node2D

static var instance: NavChunk2d = null
static var dirty_chunks: Dictionary = {}
static var group_name: StringName = &"nav_obstacles"

@export_category("Editor Preview")
## Toggle inside the editor only, To rebake at runtime use NavChunk2d.notify_change(obj_global_position) to rebake at correct chunk.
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

var chunk_lookup: Dictionary = {}
var baking_queue: Array[NavigationRegion2D] = []
var debounce_timers: Dictionary = {}
var is_queue_processing: bool = false
var chunk_last_request_time: Dictionary = {}
var chunk_last_bake_start_time: Dictionary = {}


static func notify_change(world_position: Vector2) -> void:
	if is_instance_valid(instance):
		instance._handle_world_change(world_position)
	else:
		printerr("NavChunk2d Addon Error: notify_change() invoked, but no active instance found in the active Scene Tree!")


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
	group_name = nav_source_group_name


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	if not Engine.is_editor_hint():
		await get_tree().process_frame
		
	_rebuild_chunks_layout()


func _rebuild_chunks_layout() -> void:
	for child in get_children():
		if child is NavigationRegion2D:
			child.free()

	chunk_lookup.clear()
	baking_queue.clear()
	debounce_timers.clear()
	is_queue_processing = false
	chunk_last_request_time.clear()
	chunk_last_bake_start_time.clear()

	for x in range(world_width_chunks):
		for y in range(world_height_chunks):
			_create_and_initialize_chunk(x, y)


func _create_and_initialize_chunk(chunk_x: int, chunk_y: int) -> void:
	var chunk := NavigationRegion2D.new()
	chunk.name = "NavChunk_%d_%d" % [chunk_x, chunk_y]
	add_child(chunk)
	
	chunk.bake_finished.connect(_on_chunk_bake_completed.bind(chunk))
	
	var nav_poly := NavigationPolygon.new()
	var chunk_origin := Vector2(chunk_x * chunk_size_px.x, chunk_y * chunk_size_px.y)
	var expanded_rect := Rect2(chunk_origin, chunk_size_px).grow(chunk_overlap_bleed)

	chunk.navigation_layers = nav_layer_mark
	chunk.use_edge_connections = use_edge_connections
	chunk.enabled = enable
	chunk.enter_cost = enter_cost
	chunk.travel_cost = travel_cost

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
	
	chunk.navigation_polygon = nav_poly
	
	var key := "%d_%d" % [chunk_x, chunk_y]
	chunk_lookup[key] = chunk

	chunk_last_request_time[key] = Time.get_ticks_msec()
	chunk_last_bake_start_time[key] = Time.get_ticks_msec()
	
	chunk.bake_navigation_polygon(true)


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
		if chunk_lookup.has(chunk_key):
			chunk_lookup[chunk_key].bake_navigation_polygon(true)
		return

	if debounce_timers.has(chunk_key):
		var old_timer: SceneTreeTimer = debounce_timers[chunk_key]
		var old_callback := Callable(self, "_on_debounce_timeout").bind(chunk_key)
		if old_timer and old_timer.timeout.is_connected(old_callback):
			old_timer.timeout.disconnect(old_callback)

	var new_timer := get_tree().create_timer(bake_debounce_delay)
	new_timer.timeout.connect(Callable(self, "_on_debounce_timeout").bind(chunk_key))
	debounce_timers[chunk_key] = new_timer


func _on_debounce_timeout(chunk_key: String) -> void:
	debounce_timers.erase(chunk_key)

	if chunk_lookup.has(chunk_key):
		var target_chunk = chunk_lookup[chunk_key] as NavigationRegion2D
		if not baking_queue.has(target_chunk):
			baking_queue.append(target_chunk)
			
		_process_next_bake_in_queue()


func _process_next_bake_in_queue() -> void:
	if baking_queue.is_empty() or is_queue_processing: 
		return
	
	var next_chunk = baking_queue[0]
	if next_chunk.is_baking(): 
		return

	var chunk_key = next_chunk.name.replace("NavChunk_", "")
	chunk_last_bake_start_time[chunk_key] = Time.get_ticks_msec()

	is_queue_processing = true
	next_chunk.bake_navigation_polygon(true)


func _on_chunk_bake_completed(region: NavigationRegion2D) -> void:
	baking_queue.erase(region)
	is_queue_processing = false

	var chunk_key = region.name.replace("NavChunk_", "")
	dirty_chunks[chunk_key] = Time.get_ticks_msec()

	var last_req: float = chunk_last_request_time.get(chunk_key, 0.0)
	var bake_start: float = chunk_last_bake_start_time.get(chunk_key, 0.0)

	if last_req > bake_start:
		if not baking_queue.has(region):
			baking_queue.append(region)

	
	if is_inside_tree():
		if edge_baking_delay > 0:
			for i in range(edge_baking_delay):
				await get_tree().physics_frame
		
		call_deferred("_process_next_bake_in_queue")


func _parse_coords_from_name(node_name: String) -> Vector2i:
	var parts := node_name.split("_")
	if parts.size() >= 3:
		return Vector2i(int(parts[1]), int(parts[2]))
	return Vector2i.ZERO


func _queue_editor_rebuild() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree(): 
		return
	if bake_preview:
		call_deferred("_rebuild_chunks_layout")
