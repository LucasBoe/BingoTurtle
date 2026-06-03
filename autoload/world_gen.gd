extends Node

const CellInfoEntry = preload("res://scripts/cell_info_entry.gd")


func build_precomputed_world_snapshot(seed: int, map_radius: int) -> Dictionary:
	world_manager.begin_precomputed_world_build(seed)

	var coords: Array[Vector2i] = []
	for x in range(-map_radius, map_radius + 1):
		for y in range(-map_radius, map_radius + 1):
			var coord := Vector2i(x, y)
			if coord.length_squared() > map_radius * map_radius:
				continue
			_ensure_cell_record(coord)
			coords.append(coord)

	_rebuild_edge_features(coords)
	return world_manager.capture_precomputed_world_snapshot(coords, map_radius)


func ensure_cell_record(cell_coord: Vector2i) -> void:
	_ensure_cell_record(cell_coord)


func ensure_cell_edges(cell_coord: Vector2i) -> void:
	_ensure_cell_edges(cell_coord)


func rebuild_edge_features(feature_coords: Array[Vector2i]) -> void:
	_rebuild_edge_features(feature_coords)


func _ensure_cell_record(cell_coord: Vector2i) -> void:
	if not world_manager.cell_data.has(cell_coord):
		world_manager.cell_data[cell_coord] = _build_cell_record(cell_coord)


func _build_cell_record(cell_coord: Vector2i) -> CellInfoEntry:
	var site_position := _get_site_position(cell_coord)
	var geometry := _build_voronoi_geometry(cell_coord, site_position)
	var record := CellInfoEntry.new()
	record.cell_type = _get_cell_type(cell_coord)
	record.neighbors = geometry.get("neighbors", []).duplicate()
	record.position = site_position
	record.polygon = geometry.get("polygon", PackedVector2Array())
	record.edges = []
	record.edges_initialized = false
	return record


func _build_voronoi_geometry(cell_coord: Vector2i, site_position: Vector2) -> Dictionary:
	var polygon := [
		site_position + Vector2(-world_manager.CELL_SPACING * 2.0, -world_manager.CELL_SPACING * 2.0),
		site_position + Vector2(world_manager.CELL_SPACING * 2.0, -world_manager.CELL_SPACING * 2.0),
		site_position + Vector2(world_manager.CELL_SPACING * 2.0, world_manager.CELL_SPACING * 2.0),
		site_position + Vector2(-world_manager.CELL_SPACING * 2.0, world_manager.CELL_SPACING * 2.0),
	]
	var neighbors: Array[Vector2i] = []

	for x in range(cell_coord.x - world_manager.NEIGHBOR_SEARCH_RADIUS, cell_coord.x + world_manager.NEIGHBOR_SEARCH_RADIUS + 1):
		for y in range(cell_coord.y - world_manager.NEIGHBOR_SEARCH_RADIUS, cell_coord.y + world_manager.NEIGHBOR_SEARCH_RADIUS + 1):
			var neighbor_coord := Vector2i(x, y)
			if neighbor_coord == cell_coord:
				continue

			var neighbor_site := _get_site_position(neighbor_coord)
			var clipped_polygon := _clip_polygon_to_bisector(polygon, site_position, neighbor_site)
			if clipped_polygon.size() != polygon.size() or _polygon_has_changed(polygon, clipped_polygon):
				if not clipped_polygon.is_empty() and neighbors.find(neighbor_coord) == -1:
					neighbors.append(neighbor_coord)
				polygon = clipped_polygon

			if polygon.is_empty():
				return {
					"polygon": PackedVector2Array(),
					"neighbors": neighbors,
				}

	return {
		"polygon": PackedVector2Array(polygon),
		"neighbors": neighbors,
	}


func _build_voronoi_polygon(cell_coord: Vector2i, site_position: Vector2) -> PackedVector2Array:
	return _build_voronoi_geometry(cell_coord, site_position).get("polygon", PackedVector2Array())


func _get_polygon_neighbors(cell_coord: Vector2i, site_position: Vector2) -> Array[Vector2i]:
	return _build_voronoi_geometry(cell_coord, site_position).get("neighbors", [])


func _clip_polygon_to_bisector(polygon: Array, site_a: Vector2, site_b: Vector2) -> Array:
	if polygon.is_empty():
		return []

	var clipped: Array = []
	var normal := site_b - site_a
	var threshold := (site_b.length_squared() - site_a.length_squared()) * 0.5

	for index in polygon.size():
		var current: Vector2 = polygon[index]
		var previous: Vector2 = polygon[(index - 1 + polygon.size()) % polygon.size()]
		var current_inside := current.dot(normal) <= threshold
		var previous_inside := previous.dot(normal) <= threshold

		if current_inside != previous_inside:
			clipped.append(_get_bisector_intersection(previous, current, normal, threshold))

		if current_inside:
			clipped.append(current)

	return clipped


func _get_bisector_intersection(start: Vector2, end: Vector2, normal: Vector2, threshold: float) -> Vector2:
	var segment := end - start
	var denominator := segment.dot(normal)
	if is_zero_approx(denominator):
		return start

	var t := (threshold - start.dot(normal)) / denominator
	return start.lerp(end, clampf(t, 0.0, 1.0))


func _polygon_has_changed(previous_polygon: Array, next_polygon: Array) -> bool:
	if previous_polygon.size() != next_polygon.size():
		return true

	for index in previous_polygon.size():
		if previous_polygon[index].distance_to(next_polygon[index]) > 0.01:
			return true

	return false


func _get_site_position(cell_coord: Vector2i) -> Vector2:
	var base_position := Vector2(cell_coord) * world_manager.CELL_SPACING
	var rng := RandomNumberGenerator.new()
	rng.seed = _hash_cell_coord(cell_coord)
	return base_position + Vector2(
		rng.randf_range(-world_manager.CELL_JITTER, world_manager.CELL_JITTER),
		rng.randf_range(-world_manager.CELL_JITTER, world_manager.CELL_JITTER)
	)


func _get_cell_type(cell_coord: Vector2i) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = _hash_cell_coord(cell_coord) + 97
	var roll := rng.randf()
	if roll < 0.03:
		return world_manager.CellType.tower
	if roll < 0.12:
		return world_manager.CellType.town
	if roll < 0.34:
		return world_manager.CellType.farmland
	if roll < 0.68:
		return world_manager.CellType.forest
	return world_manager.CellType.meadow


func _hash_cell_coord(cell_coord: Vector2i) -> int:
	var hash_value := int(world_manager.world_seed)
	hash_value = int(hash_value ^ int(cell_coord.x * 73856093))
	hash_value = int(hash_value ^ int(cell_coord.y * 19349663))
	return abs(hash_value)


func _build_edge_data(cell_coord: Vector2i, neighbor_coords: Array[Vector2i]) -> Array[Dictionary]:
	var edges: Array[Dictionary] = []
	var record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
	var polygon: PackedVector2Array = record.polygon if record != null else PackedVector2Array()
	if polygon.size() < 2:
		return edges

	for neighbor_coord in neighbor_coords:
		world_manager.debug_state.shared_edge_requests += 1
		var neighbor_record: CellInfoEntry = world_manager.cell_data.get(neighbor_coord, null)
		var neighbor_polygon: PackedVector2Array = neighbor_record.polygon if neighbor_record != null else PackedVector2Array()
		var shared_segment := _get_shared_edge_segment(polygon, neighbor_polygon)
		if shared_segment.is_empty():
			world_manager.debug_state.shared_edge_failures += 1
			world_manager._record_missing_edge_example(cell_coord, neighbor_coord)
			continue

		world_manager.debug_state.shared_edge_matches += 1
		edges.append({
			"start": shared_segment[0],
			"end": shared_segment[1],
			"neighbor": neighbor_coord,
			"feature": world_manager.EdgeFeature.none,
		})

	return edges


func _get_shared_edge_segment(polygon_a: PackedVector2Array, polygon_b: PackedVector2Array) -> PackedVector2Array:
	for index_a in polygon_a.size():
		var start_a: Vector2 = polygon_a[index_a]
		var end_a: Vector2 = polygon_a[(index_a + 1) % polygon_a.size()]

		for index_b in polygon_b.size():
			var start_b: Vector2 = polygon_b[index_b]
			var end_b: Vector2 = polygon_b[(index_b + 1) % polygon_b.size()]

			if _segments_match(start_a, end_a, start_b, end_b):
				return PackedVector2Array([start_a, end_a])

	return PackedVector2Array()


func _segments_match(a_start: Vector2, a_end: Vector2, b_start: Vector2, b_end: Vector2) -> bool:
	return (
		(a_start.distance_to(b_start) <= 0.25 and a_end.distance_to(b_end) <= 0.25)
		or (a_start.distance_to(b_end) <= 0.25 and a_end.distance_to(b_start) <= 0.25)
	)


func _ensure_cell_edges(cell_coord: Vector2i) -> void:
	_ensure_cell_record(cell_coord)
	var record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
	if record == null or record.edges_initialized:
		return

	var candidate_neighbors: Array[Vector2i] = record.neighbors
	if candidate_neighbors.is_empty():
		var site_position: Vector2 = record.position
		candidate_neighbors = _get_polygon_neighbors(cell_coord, site_position)

	for neighbor_coord in candidate_neighbors:
		_ensure_cell_record(neighbor_coord)

	var edges := _build_edge_data(cell_coord, candidate_neighbors)
	var neighbors: Array[Vector2i] = []
	for edge in edges:
		var neighbor_coord: Vector2i = edge.get("neighbor", cell_coord)
		if neighbors.find(neighbor_coord) == -1:
			neighbors.append(neighbor_coord)

	record.neighbors = neighbors
	record.edges = edges
	record.edges_initialized = true
	world_manager.cell_data[cell_coord] = record


func _rebuild_edge_features(feature_coords: Array[Vector2i]) -> void:
	var edge_build_start_usec := Time.get_ticks_usec()
	for cell_coord in feature_coords:
		_ensure_cell_edges(cell_coord)
	var after_edge_build_usec := Time.get_ticks_usec()
	world_manager.debug_state.rebuild_edge_build_usec = after_edge_build_usec - edge_build_start_usec
	world_manager._finalize_edge_features(feature_coords)
