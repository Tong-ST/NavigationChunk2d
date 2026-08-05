# Dynamic 2D Navigation Chunk Grid for Godot 4 🧭

An plug-and-play chunked 2D navigation grid addon for Godot 4. It is specifically designed for my city builders project.

## Features
- **Rebake at runtime** You can bake navigation region at runtime by call `NavigationChunk2d.notify_change(obj_global_posotion)` to bake at correct world chunk.
- **Debouncing:** Groups rapid placement strings or dragging inputs (like fences/roads) into a single, clean bake.
- **Low Configuration Setup:** Plug and play on any 2d project that need to manage navigation region 2d.
- **Editor Preview:** Change grid dimensions or configuration parameters and watch the navigation mesh generate instantly in the Godot 2D Viewport.

---

## Installation
1. Download or clone this repository.
2. Copy the `nav_chunk2d` folder into your project's `res://addons/` directory.
3. Open Godot and navigate to **Project ➜ Project Settings ➜ Plugins**.
4. Check the **Enable** box next to **Navigation Chunk2d**.

---

## How to Use

### 1. Set Up the Hierarchy
Create a node structure in your scene. You can add the custom `NavigationChunk` node anywhere—its parentage does not matter. Leave its child tree completely empty, as it populates itself procedurally.

```text
📦 World (Node2D)
 ├── 🧭 NavigationChunk2d (Addon)
 └── 🏢 LocalMaps (Node2D)
      ├── 🌲 TileMapsLayer   ➜ Group: ["nav_obstacles"]
      └── 🏠 House (Node2D)  ➜ Group: ["nav_obstacles"]
```

### 2. Configure Your Obstacles
Add any static world entities (Trees, Rocks, Houses, Walls) to the group matching your **Nav Polygon Setup ➜ Nav Source Group Name** (defaults to `"nav_obstacles"`). Ensure they contain a `CollisionShape2D` node on your designated navigation collision mask layer.


### 3. Notify the System on Change
Whenever you instantiate, place, or delete a structure at runtime, call the static `notify_change` method from any script in your game. Pass the global position of the event:

```gdscript
# Triggered when placing a building or chopping a tree
func place_building() -> void:
    var new_house = house_scene.instantiate()
    new_house.global_position = get_global_mouse_position()
    
    # 1. Assign group BEFORE entering tree
    new_house.add_to_group(&"nav_obstacles") 
    get_node("../Structures").add_child(new_house)
    
    # 2. Call re-bake on correct chunk base on global_position.
    NavigationChunk2d.notify_change(new_house.global_position)
```

## 4. Lazy path invalidation (Optional)
Help reduce process of agent recalculate path or other custom task, Meaning if agent not on the same baking chunk avoid doing unnecessary process.

#### Example inside your Character/Movement script:

```gdscript
# Inside your Unit/Movement script (e.g., MovementComponent.gd)

# 1. setup timer for agent.
var path_generation_timestamp: float = 0.0

func _physics_process(delta: float) -> void:
    if not is_instance_valid(current_target): 
        return

    # 2. THE ASYNC PLUG: 
    # Check if the chunk we are standing on has been modified AFTER we built our path.
    # If false, we skip calculations entirely.
    if NavigationChunk2d.is_path_invalid(global_position, path_generation_timestamp):
        _recalculate_path()
        return

    # Continue normal movement script
    var next_path_pos: Vector2 = nav_agent.get_next_path_position()
    global_position += global_position.direction_to(next_path_pos) * speed * delta


func _recalculate_path() -> void:
    nav_agent.target_position = current_target.global_position
    
    # 3. Mark timestamp when this unit generated its navigation path lines
    path_generation_timestamp = Time.get_ticks_msec()
```

---

## Configuration Parameters
- **Edge Threshold:** Pixel range near chunk edges. Buildings dropped within this frame automatically trigger a clean multi-chunk synchronized bake.
- **Nav Cell Size:** Grid voxel layout resolution. Keep this value high (**4.0 or 8.0**) to optimize vertex welding times on mass crowd loops.
- **Edge Baking Delay:** Number of frames to rest between sequential bakes when multi-chunk updates are queued, smoothing frame rate stutter profiles.
