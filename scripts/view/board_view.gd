class_name BoardView
extends Node2D

signal tile_clicked(grid_pos: Vector2i)

const UNIT_VIEW_SCENE: PackedScene = preload("res://scenes/unit_view.tscn")
const DAMAGE_LABEL_SCENE: PackedScene = preload("res://scenes/damage_label.tscn")

const PLAIN_TILES: Array[Vector2i] = [
	Vector2i(1, 2),
	Vector2i(2, 2),
	Vector2i(3, 2)
]
const FOREST_TILES: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(2, 0),
	Vector2i(3, 0)
]
const WALL_TILES: Array[Vector2i] = [
	Vector2i(10, 6),
	Vector2i(11, 6),
	Vector2i(12, 6),
	Vector2i(10, 7),
	Vector2i(11, 7),
	Vector2i(10, 8),
	Vector2i(11, 8)
]

@onready var terrain_layer: TileMapLayer = $TerrainLayer
@onready var wall_layer: TileMapLayer = $WallLayer
@onready var units_container: Node2D = $UnitsContainer
@onready var outline_overlay: Node2D = $OutlineOverlay

var _unit_views: Dictionary = {} # unit_id (int) -> UnitView
var _move_outline_tiles: Array[Vector2i] = []
var _attack_outline_tiles: Array[Vector2i] = []
var _path_tiles: Array[Vector2i] = []
var _visited_tiles: Array[Vector2i] = []
var _frontier_tiles: Array[Vector2i] = []
var _active_expansion_tile: Vector2i = Vector2i(-1, -1)
var _has_active_expansion: bool = false
var show_search_overlay: bool = true

func _ready() -> void:
	if outline_overlay != null and not outline_overlay.draw.is_connected(_on_outline_draw):
		outline_overlay.draw.connect(_on_outline_draw)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var local_pos: Vector2 = terrain_layer.to_local(get_global_mouse_position())
		var grid_pos: Vector2i = terrain_layer.local_to_map(local_pos)
		tile_clicked.emit(grid_pos)

func _pick_seeded_tile(tiles: Array[Vector2i], rng: RandomNumberGenerator) -> Vector2i:
	if tiles.is_empty():
		return Vector2i.ZERO
	return tiles[rng.randi_range(0, tiles.size() - 1)]

func render_terrain(state: BoardState, map_seed: int = 0) -> void:
	AudioManager.play_sfx(&"match_start", 0.02)
	terrain_layer.clear()
	wall_layer.clear()

	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed

	for y: int in range(state.height):
		for x: int in range(state.width):
			var pos := Vector2i(x, y)
			var t_type: int = state.get_terrain(pos)
			match t_type:
				BoardState.TERRAIN_PLAIN:
					terrain_layer.set_cell(pos, 0, _pick_seeded_tile(PLAIN_TILES, rng))
				BoardState.TERRAIN_FOREST:
					terrain_layer.set_cell(pos, 0, _pick_seeded_tile(FOREST_TILES, rng))
				BoardState.TERRAIN_WALL:
					terrain_layer.set_cell(pos, 0, _pick_seeded_tile(PLAIN_TILES, rng))
					wall_layer.set_cell(pos, 0, _pick_seeded_tile(WALL_TILES, rng))

func rebuild_units(state: BoardState) -> void:
	for child: Node in units_container.get_children():
		child.queue_free()
	_unit_views.clear()

	for u: Dictionary in state.units:
		var view: UnitView = UNIT_VIEW_SCENE.instantiate()
		units_container.add_child(view)
		var world_pos: Vector2 = terrain_layer.map_to_local(u["pos"])
		view.setup(u, world_pos)
		_unit_views[u["id"]] = view

func sync_units(state: BoardState) -> void:
	for u: Dictionary in state.units:
		var uid: int = u["id"]
		if not _unit_views.has(uid):
			continue
		var view: UnitView = _unit_views[uid]
		if view.is_dying:
			continue
		view.position = terrain_layer.map_to_local(u["pos"])
		view.update_from_data(u)

func reset_all_units(new_state: BoardState) -> void:
	for u: Dictionary in new_state.units:
		var uid: int = u["id"]
		if _unit_views.has(uid):
			var view: UnitView = _unit_views[uid]
			view.position = terrain_layer.map_to_local(u["pos"])
			view.reset_visuals(u)

func get_unit_view(unit_id: int) -> UnitView:
	return _unit_views.get(unit_id, null)

func set_active_unit(unit_id: int, ring_color: Color = UnitView.DEFAULT_ACTIVE_COLOR) -> void:
	for uid: int in _unit_views.keys():
		var view: UnitView = _unit_views[uid]
		if is_instance_valid(view):
			view.set_active_highlight(uid == unit_id, ring_color)

func clear_highlights() -> void:
	_move_outline_tiles.clear()
	_attack_outline_tiles.clear()
	_path_tiles.clear()
	_redraw_overlay()

func clear_search_overlay() -> void:
	_visited_tiles.clear()
	_frontier_tiles.clear()
	_active_expansion_tile = Vector2i(-1, -1)
	_has_active_expansion = false
	_redraw_overlay()

func set_search_overlay_enabled(enabled: bool) -> void:
	show_search_overlay = enabled
	_redraw_overlay()

func highlight_moves(tiles: Array[Vector2i]) -> void:
	clear_highlights()
	_move_outline_tiles = tiles.duplicate()
	_redraw_overlay()

func highlight_attacks(tiles: Array[Vector2i]) -> void:
	_attack_outline_tiles = tiles.duplicate()
	_redraw_overlay()

func highlight_path(path: Array) -> void:
	clear_highlights()
	for p in path:
		if p is Vector2i:
			_path_tiles.append(p)
	_redraw_overlay()

func highlight_search_data(visited: Array, frontier: Array = []) -> void:
	_visited_tiles.clear()
	_frontier_tiles.clear()
	_active_expansion_tile = Vector2i(-1, -1)
	_has_active_expansion = false
	for v in visited:
		if v is Vector2i:
			_visited_tiles.append(v)
	for f in frontier:
		if f is Vector2i:
			_frontier_tiles.append(f)
	_redraw_overlay()

func set_replay_step(visited_so_far: Array, frontier: Array = [], active_tile: Vector2i = Vector2i(-1, -1), has_active: bool = false) -> void:
	_visited_tiles.clear()
	_frontier_tiles.clear()
	for v in visited_so_far:
		if v is Vector2i:
			_visited_tiles.append(v)
	for f in frontier:
		if f is Vector2i:
			_frontier_tiles.append(f)
	_active_expansion_tile = active_tile
	_has_active_expansion = has_active
	_redraw_overlay()

func _redraw_overlay() -> void:
	if outline_overlay != null:
		outline_overlay.queue_redraw()

func spawn_damage_label(grid_pos: Vector2i, amount: int, color: Color = Color(1.0, 0.25, 0.25, 1.0)) -> void:
	if amount <= 0 or units_container == null:
		return

	var popup: DamageLabel = DAMAGE_LABEL_SCENE.instantiate()
	var center_pos: Vector2 = terrain_layer.map_to_local(grid_pos)
	popup.position = center_pos + Vector2(0.0, -14.0)
	units_container.add_child(popup)
	popup.play(amount, color)

func _on_outline_draw() -> void:
	var tile_size: float = 16.0
	if terrain_layer != null and terrain_layer.tile_set != null:
		tile_size = float(terrain_layer.tile_set.tile_size.x)

	if show_search_overlay:
		if not _visited_tiles.is_empty():
			_draw_tile_fills(_visited_tiles, Color(0.20, 0.75, 0.95, 0.55), tile_size)
		if not _frontier_tiles.is_empty():
			_draw_tile_fills(_frontier_tiles, Color(0.95, 0.65, 0.15, 0.55), tile_size)
		if _has_active_expansion:
			_draw_tile_fills([_active_expansion_tile], Color(1.0, 0.95, 0.35, 0.85), tile_size)

	if not _move_outline_tiles.is_empty():
		_draw_outer_outline(_move_outline_tiles, Color(1.0, 1.0, 1.0, 0.9), tile_size)

	if not _attack_outline_tiles.is_empty():
		_draw_outer_outline(_attack_outline_tiles, Color(0.95, 0.25, 0.25, 0.95), tile_size)

	if not _path_tiles.is_empty():
		_draw_path_markers(_path_tiles, Color(0.95, 0.95, 0.25, 0.85), tile_size)

func _draw_tile_fills(tiles: Array[Vector2i], color: Color, tile_size: float = 16.0) -> void:
	for t: Vector2i in tiles:
		var top_left: Vector2 = _tile_top_left(t, tile_size)
		outline_overlay.draw_rect(Rect2(top_left, Vector2(tile_size, tile_size)), color)

func _draw_outer_outline(tiles: Array[Vector2i], color: Color, tile_size: float = 16.0) -> void:
	var tile_set_map: Dictionary = {}
	for t: Vector2i in tiles:
		tile_set_map[t] = true

	var thickness: float = 1.0
	for t: Vector2i in tiles:
		var top_left: Vector2 = _tile_top_left(t, tile_size)

		if not tile_set_map.has(t + Vector2i(0, -1)):
			outline_overlay.draw_rect(Rect2(top_left, Vector2(tile_size, thickness)), color)
		if not tile_set_map.has(t + Vector2i(0, 1)):
			outline_overlay.draw_rect(Rect2(top_left + Vector2(0, tile_size - thickness), Vector2(tile_size, thickness)), color)
		if not tile_set_map.has(t + Vector2i(-1, 0)):
			outline_overlay.draw_rect(Rect2(top_left, Vector2(thickness, tile_size)), color)
		if not tile_set_map.has(t + Vector2i(1, 0)):
			outline_overlay.draw_rect(Rect2(top_left + Vector2(tile_size - thickness, 0), Vector2(thickness, tile_size)), color)

func _draw_path_markers(tiles: Array[Vector2i], color: Color, tile_size: float = 16.0) -> void:
	var inset: float = max(2.0, floor(tile_size * 0.25))
	var marker_size: float = max(2.0, tile_size - inset * 2.0)

	for t: Vector2i in tiles:
		var top_left: Vector2 = _tile_top_left(t, tile_size) + Vector2(inset, inset)
		outline_overlay.draw_rect(Rect2(top_left, Vector2(marker_size, marker_size)), color)

func _tile_top_left(grid_pos: Vector2i, tile_size: float) -> Vector2:
	var local_center: Vector2 = terrain_layer.map_to_local(grid_pos)
	return outline_overlay.to_local(terrain_layer.to_global(local_center)) - Vector2(tile_size * 0.5, tile_size * 0.5)
