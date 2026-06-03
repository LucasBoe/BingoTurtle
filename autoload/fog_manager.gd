extends Node

enum FogState {
	UNSEEN,
	SEEN,
	REMEMBERED,
}

const UNSEEN_COLOR := Color(0.0, 0.0, 0.0, 1.0)
const REMEMBERED_COLOR := Color(0.0, 0.0, 0.0, 0.45)
const SEEN_COLOR := Color(0.0, 0.0, 0.0, 0.0)

var is_initialized := false
var visited_cells: Dictionary = {}
var cell_fog_states: Dictionary = {}
var active_visible_cells: Dictionary = {}
var current_player_cell := Vector2i.ZERO


func initialize_fog() -> void:
	visited_cells.clear()
	cell_fog_states.clear()
	active_visible_cells.clear()
	current_player_cell = Vector2i.ZERO
	is_initialized = true


func reveal_cell(cell_coord: Vector2i) -> void:
	visited_cells[cell_coord] = true
	cell_fog_states[cell_coord] = FogState.SEEN
	active_visible_cells[cell_coord] = true


func remember_cell(cell_coord: Vector2i) -> void:
	if not visited_cells.has(cell_coord):
		return

	active_visible_cells.erase(cell_coord)
	cell_fog_states[cell_coord] = FogState.REMEMBERED


func hide_cell(cell_coord: Vector2i) -> void:
	visited_cells.erase(cell_coord)
	active_visible_cells.erase(cell_coord)
	cell_fog_states.erase(cell_coord)


func update_player_visibility(cell_coord: Vector2i, neighbor_cells: Array[Vector2i]) -> void:
	if not is_initialized:
		return

	current_player_cell = cell_coord

	var next_visible_cells: Dictionary = {}
	next_visible_cells[cell_coord] = true
	for neighbor_cell in neighbor_cells:
		next_visible_cells[neighbor_cell] = true

	for visible_cell in active_visible_cells.keys():
		if next_visible_cells.has(visible_cell):
			continue
		remember_cell(visible_cell)

	for visible_cell in next_visible_cells.keys():
		reveal_cell(visible_cell)

	active_visible_cells = next_visible_cells


func handle_cells_leaving_active_range(active_cells: Array[Vector2i]) -> void:
	var active_lookup: Dictionary = {}
	for cell_coord in active_cells:
		active_lookup[cell_coord] = true

	for cell_coord in cell_fog_states.keys():
		if active_lookup.has(cell_coord):
			continue
		if cell_fog_states[cell_coord] == FogState.SEEN:
			cell_fog_states[cell_coord] = FogState.REMEMBERED
			active_visible_cells.erase(cell_coord)


func get_cell_fog_state(cell_coord: Vector2i) -> int:
	return cell_fog_states.get(cell_coord, FogState.UNSEEN)


func get_fog_color(cell_coord: Vector2i) -> Color:
	match get_cell_fog_state(cell_coord):
		FogState.SEEN:
			return SEEN_COLOR
		FogState.REMEMBERED:
			return REMEMBERED_COLOR
		_:
			return UNSEEN_COLOR


func is_cell_revealed(cell_coord: Vector2i) -> bool:
	return get_cell_fog_state(cell_coord) == FogState.SEEN


func clear_fog() -> void:
	visited_cells.clear()
	cell_fog_states.clear()
	active_visible_cells.clear()
	current_player_cell = Vector2i.ZERO
	is_initialized = false
