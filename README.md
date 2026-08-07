# Dynamic 2D Navigation Chunk Grid for Godot 4 🧭

An plug-and-play chunked 2D navigation grid addon for Godot 4. It is specifically designed for my city builders project.

## Features
- **Rebake at runtime** You can bake navigation region at runtime by call `NavChunk2d.notify_change(obj_global_posotion)` to bake at correct world chunk.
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
Create a node structure in your scene. You can add the custom `NavigationChunk` node anywhere does not matter. But setup correct Group is what you need.

```text
 World (Node2D)
 ├── NavChunk2d (Addon)
 └── LocalMaps (Node2D)
     ├── TileMapsLayer   ➜ Group: ["nav_obstacles"]
     └── House (Node2D)  ➜ Group: ["nav_obstacles"]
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
    get_node("../LocalMaps").add_child(new_house)
    
    # 2. Call re-bake on correct chunk base on global_position.
    NavChunk2d.notify_change(new_house.global_position)
```

### 4. Use NavChunkStructure (Optional)
Instead of manually call `Navchunk2d.notify_change(obj_pos)`, You can add `NavChunkStructure` Node to be child of node you want to dynamically rebake everytime that node enter/exit SceneTree.

```text
 Home
 └── OtherNode...
 └── NavChunkStructure (make sure to set layer accordingly with NavChunk2d)
     └── CollisionShape2d or CollisionPolygon2d
```
This node automatically add_to_group with the same group name that you set on main NavChunk2d default with "nav_obstacles"

### ***Reccommend to rebake when necessary e.g. permenent building, structure change, Since it can be heavy, Try using avoidance with Godot NavigationObstacle2d on object that enter/exit tree repeatedly.***

## Configuration Parameters
- **Edge Threshold:** Pixel range near chunk edges. Buildings dropped within this frame automatically trigger a clean multi-chunk synchronized bake.
- **Edge Baking Delay:** Number of frames to rest between sequential bakes when multi-chunk updates are queued, smoothing frame rate stutter profiles.
- **Bake Debounce Delay:** Set delay frame of rapid placement strings or dragging inputs (like fences/roads) into a single bake.