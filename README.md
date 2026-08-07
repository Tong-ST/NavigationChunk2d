# Dynamic 2D Navigation Chunk Grid for Godot 4 🧭

An plug-and-play chunked 2D navigation grid addon for Godot 4. It is specifically designed for my city builders project.
Includes both a `NavigationRegion2D` implementation (`NavigationChunk2d`) and a low-level `NavigationServer2D` implementation (`NavigationChunk2dServer`).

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
Create a node structure in your scene. You can add either `NavigationChunk2d` or `NavigationChunk2dServer` anywhere—its parentage does not matter. Leave its child tree completely empty, as it populates itself procedurally.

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
    # or if using low-level server variant:
    # NavigationChunk2dServer.notify_change(new_house.global_position)
```

## Configuration Parameters
- **Edge Threshold:** Pixel range near chunk edges. Buildings dropped within this frame automatically trigger a clean multi-chunk synchronized bake.
- **Nav Cell Size:** Grid voxel layout resolution. Keep this value high (**4.0 or 8.0**) to optimize vertex welding times on mass crowd loops.
- **Edge Baking Delay:** Number of frames to rest between sequential bakes when multi-chunk updates are queued, smoothing frame rate stutter profiles.
- **Server Parse Scope Root:** Optional `NodePath` on `NavigationChunk2dServer` that limits source-geometry parsing to a subtree (for example, your `LocalMaps` node). This usually reduces runtime bake CPU cost because the parser no longer traverses the full scene tree.
- **Server Debug Visual:** `NavigationChunk2dServer` has optional polygon debug draw toggles:
  - `Debug Visual In Editor` = `true` by default
  - `Debug Visual In Game` = `false` by default (no runtime debug draw overhead unless enabled)
