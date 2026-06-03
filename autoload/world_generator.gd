extends Node

signal progress_changed(progress: float, status: String)
signal generation_completed(seed: int)

const ENABLE_PRECOMPUTED_WORLD := true
const PRECOMPUTED_MAP_RADIUS := 28
const RECORD_BATCH_SIZE := 120
const EDGE_BATCH_SIZE := 80

var is_initialized := false
var is_generating := false
var world_seed := 0
var map_radius := PRECOMPUTED_MAP_RADIUS
var precomputed_cell_data: Dictionary = {}
var precomputed_coords: Array[Vector2i] = []
var coord_lookup: Dictionary = {}


func clear() -> void:
	is_initialized = false
	is_generating = false
	world_seed = 0
	map_radius = PRECOMPUTED_MAP_RADIUS
	precomputed_cell_data.clear()
	precomputed_coords.clear()
	coord_lookup.clear()


func generate_world(seed: int) -> Dictionary:
	clear()
	if not ENABLE_PRECOMPUTED_WORLD:
		return {}

	world_seed = seed
	var started_usec := Time.get_ticks_usec()
	var snapshot := world_manager.build_precomputed_world_snapshot(world_seed, map_radius)
	precomputed_cell_data = snapshot.get("cell_data", {})
	precomputed_coords = snapshot.get("coords", [])
	coord_lookup = snapshot.get("coord_lookup", {})
	is_initialized = not precomputed_cell_data.is_empty()
	if is_initialized:
		print(
			"[world_generator] precompute_ms=%.2f radius=%s cells=%s"
			% [
				float(Time.get_ticks_usec() - started_usec) / 1000.0,
				map_radius,
				precomputed_coords.size(),
			]
		)
	return get_snapshot()


func generate_world_async(seed: int) -> void:
	clear()
	if not ENABLE_PRECOMPUTED_WORLD:
		generation_completed.emit(seed)
		return

	is_generating = true
	world_seed = seed
	var coords := _build_map_coords(map_radius)
	precomputed_coords = coords
	for coord in coords:
		coord_lookup[coord] = true

	var started_usec := Time.get_ticks_usec()
	world_manager.begin_precomputed_world_build(world_seed)
	progress_changed.emit(0.0, "Surveying terrain")
	await get_tree().process_frame

	var index := 0
	while index < coords.size():
		index = world_manager.precompute_record_batch(coords, index, RECORD_BATCH_SIZE)
		var progress := _map_progress(index, coords.size(), 0.0, 0.58)
		progress_changed.emit(progress, "Surveying terrain")
		await get_tree().process_frame

	index = 0
	while index < coords.size():
		index = world_manager.precompute_edge_batch(coords, index, EDGE_BATCH_SIZE)
		var progress := _map_progress(index, coords.size(), 0.58, 0.88)
		progress_changed.emit(progress, "Carving borders")
		await get_tree().process_frame

	progress_changed.emit(0.92, "Tracing roads and rivers")
	await get_tree().process_frame
	world_manager.finalize_precomputed_world(coords)

	var snapshot := world_manager.capture_precomputed_world_snapshot(coords, map_radius)
	precomputed_cell_data = snapshot.get("cell_data", {})
	precomputed_coords = snapshot.get("coords", [])
	coord_lookup = snapshot.get("coord_lookup", {})
	is_initialized = not precomputed_cell_data.is_empty()
	is_generating = false
	progress_changed.emit(1.0, "Ready")
	if is_initialized:
		print(
			"[world_generator] precompute_ms=%.2f radius=%s cells=%s"
			% [
				float(Time.get_ticks_usec() - started_usec) / 1000.0,
				map_radius,
				precomputed_coords.size(),
			]
		)
	generation_completed.emit(world_seed)


func get_snapshot() -> Dictionary:
	return {
		"cell_data": precomputed_cell_data.duplicate(true),
		"coords": precomputed_coords.duplicate(),
		"coord_lookup": coord_lookup.duplicate(),
		"map_radius": map_radius,
	}


func has_precomputed_world() -> bool:
	return ENABLE_PRECOMPUTED_WORLD and is_initialized


func is_coord_in_bounds(cell_coord: Vector2i) -> bool:
	return coord_lookup.has(cell_coord)


func get_coords_in_radius(center_coord: Vector2i, radius: int) -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	if not has_precomputed_world():
		return coords

	for x in range(center_coord.x - radius, center_coord.x + radius + 1):
		for y in range(center_coord.y - radius, center_coord.y + radius + 1):
			var coord := Vector2i(x, y)
			if center_coord.distance_squared_to(coord) > radius * radius:
				continue
			if not coord_lookup.has(coord):
				continue
			coords.append(coord)

	return coords


func _build_map_coords(radius: int) -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	for x in range(-radius, radius + 1):
		for y in range(-radius, radius + 1):
			var coord := Vector2i(x, y)
			if coord.length_squared() > radius * radius:
				continue
			coords.append(coord)
	return coords


func _map_progress(current: int, total: int, start: float, finish: float) -> float:
	if total <= 0:
		return finish
	return lerpf(start, finish, float(current) / float(total))
