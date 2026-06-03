extends Node

const CellInfoEntry = preload("res://scripts/cell_info_entry.gd")
const WorldState = preload("res://scripts/world_state.gd")
const WorldDebugState = preload("res://scripts/world_debug_state.gd")

enum CellType {
	forest,
	meadow,
	farmland,
	town,
	tower,
}

enum EdgeFeature {
	none,
	road,
	river,
}

const CELL_SCENE: PackedScene = preload("res://scenes/cell.tscn")
const CELL_SPACING := 320.0
const CELL_JITTER := 96.0
const GENERATION_RADIUS := 4
const RETENTION_BUFFER := 2
const NEIGHBOR_SEARCH_RADIUS := 2
const UPDATE_DISTANCE_THRESHOLD := CELL_SPACING * 0.5
const ROAD_SPEED_MULTIPLIER := 1.4
const FOREST_SPEED_MULTIPLIER := 0.8
const ROAD_DETECTION_DISTANCE := 20.0
const FEATURE_DATA_BUFFER := 8
const DATA_RETENTION_BUFFER := 3
const RIVER_SOURCE_THRESHOLD := 0.05
const RIVER_MIN_HEIGHT := 0.58
const RIVER_STEP_CLIMB_TOLERANCE := 0.04
const MAX_SETTLEMENT_ROAD_LINKS := 1
const TOWN_ROAD_HUB_CHANCE := 0.10
const FARMLAND_ROAD_LINK_CHANCE := 0.35
const ROAD_MAX_LINK_DISTANCE := CELL_SPACING * 8.0
const MAX_RIVER_SOURCES := 1
const POINT_HEIGHT_LOCAL_VARIATION := 0.03
const RIVER_POTENTIAL_LOCAL_VARIATION := 0.006
const RIVER_FLOW_SLOPE := 0.00095
const RIVER_FLOW_MACRO_AMPLITUDE := 0.045
const RIVER_DIRECTIONAL_ALIGN_WEIGHT := 0.085
const RIVER_LANE_SPACING := CELL_SPACING * 6.0
const RIVER_LANE_SELECTION_CHANCE := 0.4
const RIVER_BOUNDARY_MARGIN := CELL_SPACING * 1.25
const RIVER_BACKTRACK_PENALTY := 6.0
const RIVER_LATERAL_DRIFT_PENALTY := 0.18
const VERTEX_HEIGHT_EPSILON := 0.005
const VERTEX_CLIMB_TOLERANCE := 0.02
const ENABLE_WORLD_DEBUG_LOGS := true
const DEBUG_FAILURE_SAMPLE_LIMIT := 8

var is_initialized := false
var uses_precomputed_world := false
var world_seed := 0
var cell_data: Dictionary = {}
var world_state: WorldState = WorldState.new()
var cell_nodes: Dictionary = {}
var tracked_player_position := Vector2.ZERO
var last_generation_position := Vector2.INF
var last_player_cell := Vector2i(999999, 999999)
var last_feature_center_coord := Vector2i(999999, 999999)
var world_root: Node2D = null
var road_path_cache: Dictionary = {}
var debug_state: WorldDebugState = WorldDebugState.new()


func _process(_delta: float) -> void:
	if not is_initialized:
		return

	var player_position := _get_tracked_player_position()
	if last_generation_position == Vector2.INF \
			or last_generation_position.distance_to(player_position) >= UPDATE_DISTANCE_THRESHOLD:
		update_cells_around_position(player_position)


func initialize_world(seed: int = 0) -> void:
	world_seed = seed if seed != 0 else Time.get_unix_time_from_system()
	uses_precomputed_world = false
	_reset_world_state_data()
	road_path_cache.clear()
	_clear_cell_nodes()
	tracked_player_position = Vector2.ZERO
	last_generation_position = Vector2.INF
	last_player_cell = Vector2i(999999, 999999)
	last_feature_center_coord = Vector2i(999999, 999999)
	if world_generator.has_precomputed_world() and world_generator.world_seed == world_seed:
		var snapshot := world_generator.get_snapshot()
		_load_cell_data_snapshot(snapshot.get("cell_data", {}))
		uses_precomputed_world = true
	elif world_generator.ENABLE_PRECOMPUTED_WORLD:
		var snapshot := world_generator.generate_world(world_seed)
		if not snapshot.is_empty():
			_load_cell_data_snapshot(snapshot.get("cell_data", {}))
			uses_precomputed_world = world_generator.has_precomputed_world()
	is_initialized = true
	set_process(true)
	_ensure_world_root()
	update_cells_around_position(tracked_player_position)


func generate_world(seed: int = 0) -> void:
	initialize_world(seed)


func update_cells_around_player() -> void:
	update_cells_around_position(_get_tracked_player_position())


func update_cells_around_position(world_position: Vector2) -> void:
	if not is_initialized:
		return

	var update_start_usec := Time.get_ticks_usec()
	_reset_debug_metrics()
	_ensure_world_root()
	tracked_player_position = world_position
	last_generation_position = world_position

	var center_coord := world_to_cell_coord(world_position)
	if center_coord == last_feature_center_coord:
		_update_fog_for_player_cell(center_coord)
		_log_generation_debug(
			center_coord,
			[],
			[],
			Time.get_ticks_usec() - update_start_usec,
			0,
			0,
			0,
			Time.get_ticks_usec() - update_start_usec
		)
		return

	var active_coords: Array[Vector2i] = []
	var feature_coords: Array[Vector2i] = []
	var feature_radius := GENERATION_RADIUS + FEATURE_DATA_BUFFER
	if uses_precomputed_world and world_generator.has_precomputed_world():
		feature_coords = world_generator.get_coords_in_radius(center_coord, feature_radius)
		active_coords = world_generator.get_coords_in_radius(center_coord, GENERATION_RADIUS)
		for coord in active_coords:
			_ensure_cell_instance(coord)
	else:
		for x in range(center_coord.x - feature_radius, center_coord.x + feature_radius + 1):
			for y in range(center_coord.y - feature_radius, center_coord.y + feature_radius + 1):
				var coord := Vector2i(x, y)
				var distance_squared := center_coord.distance_squared_to(coord)
				if distance_squared > feature_radius * feature_radius:
					continue
				_ensure_cell_record(coord)
				feature_coords.append(coord)

				if distance_squared > GENERATION_RADIUS * GENERATION_RADIUS:
					continue
				active_coords.append(coord)
				_ensure_cell_instance(coord)

	var after_generation_usec := Time.get_ticks_usec()
	if not uses_precomputed_world:
		_rebuild_edge_features(feature_coords)
	var after_feature_rebuild_usec := Time.get_ticks_usec()
	_update_fog_for_player_cell(center_coord)
	_refresh_instanced_cells()
	var after_refresh_usec := Time.get_ticks_usec()
	_cull_distant_cells(center_coord)
	var after_cull_usec := Time.get_ticks_usec()
	last_feature_center_coord = center_coord
	_log_generation_debug(
		center_coord,
		active_coords,
		feature_coords,
		after_generation_usec - update_start_usec,
		after_feature_rebuild_usec - after_generation_usec,
		after_refresh_usec - after_feature_rebuild_usec,
		after_cull_usec - after_refresh_usec,
		after_cull_usec - update_start_usec
	)


func world_to_cell_coord(world_position: Vector2) -> Vector2i:
	return Vector2i(
		roundi(world_position.x / CELL_SPACING),
		roundi(world_position.y / CELL_SPACING)
	)


func set_cell_data(cell_coord: Vector2i, data: CellInfoEntry) -> void:
	cell_data[cell_coord] = data


func get_cell_data(cell_coord: Vector2i) -> CellInfoEntry:
	return cell_data.get(cell_coord, null)


func clear_world() -> void:
	world_generator.clear()
	_reset_world_state_data()
	road_path_cache.clear()
	_clear_cell_nodes()
	uses_precomputed_world = false
	world_seed = 0
	tracked_player_position = Vector2.ZERO
	last_generation_position = Vector2.INF
	last_player_cell = Vector2i(999999, 999999)
	last_feature_center_coord = Vector2i(999999, 999999)
	is_initialized = false
	set_process(false)


func _reset_world_state_data() -> void:
	world_state.clear()
	cell_data = world_state.records


func _load_cell_data_snapshot(snapshot: Dictionary) -> void:
	world_state.load_serialized_records(snapshot)
	cell_data = world_state.records


func _serialize_cell_data_snapshot() -> Dictionary:
	world_state.records = cell_data
	return world_state.serialize_records()


func _reset_debug_metrics() -> void:
	debug_state.reset()


func _ensure_world_root() -> void:
	var current_scene := get_tree().current_scene
	if current_scene == null:
		return

	if is_instance_valid(world_root) and world_root.get_parent() == current_scene:
		return

	if is_instance_valid(world_root):
		world_root.queue_free()

	world_root = Node2D.new()
	world_root.name = "world_root"
	world_root.z_index = -10
	current_scene.add_child(world_root)


func begin_precomputed_world_build(seed: int) -> void:
	world_seed = seed
	_reset_world_state_data()
	road_path_cache.clear()
	_reset_debug_metrics()


func precompute_record_batch(coords: Array[Vector2i], start_index: int, batch_size: int) -> int:
	var end_index := mini(coords.size(), start_index + batch_size)
	for index in range(start_index, end_index):
		_ensure_cell_record(coords[index])
	return end_index


func precompute_edge_batch(coords: Array[Vector2i], start_index: int, batch_size: int) -> int:
	var end_index := mini(coords.size(), start_index + batch_size)
	for index in range(start_index, end_index):
		_ensure_cell_edges(coords[index])
	return end_index


func finalize_precomputed_world(coords: Array[Vector2i]) -> void:
	_finalize_edge_features(coords)


func capture_precomputed_world_snapshot(coords: Array[Vector2i], map_radius: int) -> Dictionary:
	var coord_lookup: Dictionary = {}
	for coord in coords:
		coord_lookup[coord] = true
	return {
		"cell_data": _serialize_cell_data_snapshot(),
		"coords": coords.duplicate(),
		"coord_lookup": coord_lookup,
		"map_radius": map_radius,
	}


func build_precomputed_world_snapshot(seed: int, map_radius: int) -> Dictionary:
	return world_gen.build_precomputed_world_snapshot(seed, map_radius)


func _ensure_cell_record(cell_coord: Vector2i) -> void:
	world_gen.ensure_cell_record(cell_coord)


func _ensure_cell_instance(cell_coord: Vector2i) -> void:
	_ensure_cell_record(cell_coord)

	if cell_nodes.has(cell_coord):
		return

	if not is_instance_valid(world_root):
		return

	var cell_instance := CELL_SCENE.instantiate()
	var record: CellInfoEntry = cell_data[cell_coord]
	var polygon: PackedVector2Array = record.polygon
	var local_polygon := PackedVector2Array()
	for point in polygon:
		local_polygon.append(point - record.position)

	world_root.add_child(cell_instance)
	cell_nodes[cell_coord] = cell_instance
	cell_instance.name = "cell_%s_%s" % [cell_coord.x, cell_coord.y]
	cell_instance.call(
		"apply_cell",
		record,
		local_polygon,
		_get_cell_color(record.cell_type),
		fog_manager.get_fog_color(cell_coord)
	)


func _build_cell_record(cell_coord: Vector2i) -> CellInfoEntry:
	return world_gen._build_cell_record(cell_coord)


func _build_voronoi_geometry(cell_coord: Vector2i, site_position: Vector2) -> Dictionary:
	return world_gen._build_voronoi_geometry(cell_coord, site_position)


func _build_voronoi_polygon(cell_coord: Vector2i, site_position: Vector2) -> PackedVector2Array:
	return world_gen._build_voronoi_polygon(cell_coord, site_position)


func _get_polygon_neighbors(cell_coord: Vector2i, site_position: Vector2) -> Array[Vector2i]:
	return world_gen._get_polygon_neighbors(cell_coord, site_position)


func _clip_polygon_to_bisector(polygon: Array, site_a: Vector2, site_b: Vector2) -> Array:
	return world_gen._clip_polygon_to_bisector(polygon, site_a, site_b)


func _get_bisector_intersection(
		start: Vector2,
		end: Vector2,
		normal: Vector2,
		threshold: float
) -> Vector2:
	return world_gen._get_bisector_intersection(start, end, normal, threshold)


func _polygon_has_changed(previous_polygon: Array, next_polygon: Array) -> bool:
	return world_gen._polygon_has_changed(previous_polygon, next_polygon)


func _cull_distant_cells(center_coord: Vector2i) -> void:
	var instance_retention_radius := GENERATION_RADIUS + RETENTION_BUFFER
	var data_retention_radius := GENERATION_RADIUS + FEATURE_DATA_BUFFER + DATA_RETENTION_BUFFER
	var node_coords_to_remove: Array[Vector2i] = []
	var data_coords_to_remove: Array[Vector2i] = []
	var retained_coords: Array[Vector2i] = []

	for cell_coord in cell_data.keys():
		var distance_squared := center_coord.distance_squared_to(cell_coord)
		if distance_squared <= instance_retention_radius * instance_retention_radius:
			retained_coords.append(cell_coord)
		if not uses_precomputed_world and distance_squared > data_retention_radius * data_retention_radius:
			data_coords_to_remove.append(cell_coord)

	for cell_coord in cell_nodes.keys():
		if center_coord.distance_squared_to(cell_coord) > instance_retention_radius * instance_retention_radius:
			node_coords_to_remove.append(cell_coord)

	fog_manager.handle_cells_leaving_active_range(retained_coords)

	for cell_coord in node_coords_to_remove:
		var cell_node: Node = cell_nodes.get(cell_coord)
		if is_instance_valid(cell_node):
			cell_node.queue_free()
		cell_nodes.erase(cell_coord)

	for cell_coord in data_coords_to_remove:
		cell_data.erase(cell_coord)


func _clear_cell_nodes() -> void:
	for cell_coord in cell_nodes.keys():
		var cell_node: Node = cell_nodes[cell_coord]
		if is_instance_valid(cell_node):
			cell_node.queue_free()
	cell_nodes.clear()

	if is_instance_valid(world_root):
		world_root.queue_free()
	world_root = null


func _get_tracked_player_position() -> Vector2:
	if entity_manager.player is Node2D:
		return entity_manager.player.global_position
	return tracked_player_position


func _get_site_position(cell_coord: Vector2i) -> Vector2:
	return world_gen._get_site_position(cell_coord)


func _get_cell_type(cell_coord: Vector2i) -> int:
	return world_gen._get_cell_type(cell_coord)


func _hash_cell_coord(cell_coord: Vector2i) -> int:
	return world_gen._hash_cell_coord(cell_coord)


func _build_edge_data(cell_coord: Vector2i, neighbor_coords: Array[Vector2i]) -> Array[Dictionary]:
	return world_gen._build_edge_data(cell_coord, neighbor_coords)


func _get_shared_edge_segment(
		polygon_a: PackedVector2Array,
		polygon_b: PackedVector2Array
) -> PackedVector2Array:
	return world_gen._get_shared_edge_segment(polygon_a, polygon_b)


func _segments_match(a_start: Vector2, a_end: Vector2, b_start: Vector2, b_end: Vector2) -> bool:
	return world_gen._segments_match(a_start, a_end, b_start, b_end)


func _record_missing_edge_example(cell_coord: Vector2i, neighbor_coord: Vector2i) -> void:
	_record_debug_example(debug_state.missing_edge_examples, "%s->%s" % [str(cell_coord), str(neighbor_coord)])


func _record_debug_example(storage: Array[String], example: String) -> void:
	if storage.size() >= DEBUG_FAILURE_SAMPLE_LIMIT:
		return

	storage.append(example)


func _ensure_cell_edges(cell_coord: Vector2i) -> void:
	world_gen.ensure_cell_edges(cell_coord)


func _find_neighbor_for_polygon_edge(
		cell_coord: Vector2i,
		site_position: Vector2,
		start: Vector2,
		end: Vector2
) -> Vector2i:
	var midpoint := start.lerp(end, 0.5)
	var best_neighbor: Vector2i = cell_coord
	var best_error: float = INF

	for x in range(cell_coord.x - NEIGHBOR_SEARCH_RADIUS, cell_coord.x + NEIGHBOR_SEARCH_RADIUS + 1):
		for y in range(cell_coord.y - NEIGHBOR_SEARCH_RADIUS, cell_coord.y + NEIGHBOR_SEARCH_RADIUS + 1):
			var neighbor_coord := Vector2i(x, y)
			if neighbor_coord == cell_coord:
				continue

			var neighbor_site: Vector2 = _get_site_position(neighbor_coord)
			var start_error: float = abs(
				start.distance_squared_to(site_position) - start.distance_squared_to(neighbor_site)
			)
			var end_error: float = abs(
				end.distance_squared_to(site_position) - end.distance_squared_to(neighbor_site)
			)
			var midpoint_error: float = abs(
				midpoint.distance_squared_to(site_position) - midpoint.distance_squared_to(neighbor_site)
			)
			var total_error: float = midpoint_error * 4.0 + start_error + end_error
			if total_error < best_error:
				best_error = total_error
				best_neighbor = neighbor_coord

	if best_error > 2.0:
		return cell_coord

	return best_neighbor


func _rebuild_edge_features(feature_coords: Array[Vector2i]) -> void:
	world_gen.rebuild_edge_features(feature_coords)


func _finalize_edge_features(feature_coords: Array[Vector2i]) -> void:
	world_features.finalize_edge_features(feature_coords)


func _repair_feature_edge_reciprocity(feature_coords: Array[Vector2i]) -> void:
	world_features.repair_feature_edge_reciprocity(feature_coords)


func _capture_adjacency_debug_stats(feature_coords: Array[Vector2i]) -> void:
	world_features.capture_adjacency_debug_stats(feature_coords)


func _build_connection_graph(feature_coords: Array[Vector2i]) -> Dictionary:
	return world_features.build_connection_graph(feature_coords)


func _build_road_network(feature_coords: Array[Vector2i], connection_graph: Dictionary) -> Dictionary:
	return world_features.build_road_network(feature_coords, connection_graph)


func _build_river_network(connection_graph: Dictionary) -> Dictionary:
	return world_features.build_river_network(connection_graph)


func _is_river_source(cell_coord: Vector2i) -> bool:
	var cell_height := _get_cell_height(cell_coord)
	if cell_height < RIVER_MIN_HEIGHT:
		return false

	var downhill_neighbor := _get_river_step_neighbor(cell_coord, cell_coord, {})
	if downhill_neighbor == cell_coord:
		return false

	var rng := RandomNumberGenerator.new()
	rng.seed = _hash_cell_coord(cell_coord) + 701
	return rng.randf() < RIVER_SOURCE_THRESHOLD


func _get_downhill_neighbor(cell_coord: Vector2i, active_lookup: Dictionary) -> Vector2i:
	var record: CellInfoEntry = cell_data.get(cell_coord, null)
	var current_height := _get_cell_height(cell_coord)
	var best_neighbor := cell_coord
	var best_height := current_height
	var neighbors: Array[Vector2i] = record.neighbors if record != null else []

	for neighbor_coord in neighbors:
		if not active_lookup.is_empty() and not active_lookup.has(neighbor_coord):
			continue

		var neighbor_height := _get_cell_height(neighbor_coord)
		if neighbor_height < best_height - 0.02:
			best_height = neighbor_height
			best_neighbor = neighbor_coord

	return best_neighbor


func _get_river_step_neighbor(
		cell_coord: Vector2i,
		previous_coord: Vector2i,
		active_lookup: Dictionary
) -> Vector2i:
	var record: CellInfoEntry = cell_data.get(cell_coord, null)
	var current_height := _get_cell_height(cell_coord)
	var edges: Array = record.edges if record != null else []
	var candidate_edges: Array = []

	if previous_coord == cell_coord:
		candidate_edges = edges
	else:
		var incoming_edge: Dictionary = {}
		for edge in edges:
			if edge.get("neighbor", cell_coord) == previous_coord:
				incoming_edge = edge
				break

		if incoming_edge.is_empty():
			candidate_edges = edges
		else:
			for edge in edges:
				if edge.get("neighbor", cell_coord) == previous_coord:
					continue
				if _edges_share_vertex(incoming_edge, edge):
					candidate_edges.append(edge)

	var best_neighbor := cell_coord
	var best_height := current_height
	var fallback_neighbor := cell_coord
	var fallback_height := INF

	for edge in candidate_edges:
		var neighbor_coord: Vector2i = edge.get("neighbor", cell_coord)
		if neighbor_coord == cell_coord:
			continue
		if not active_lookup.is_empty() and not active_lookup.has(neighbor_coord):
			continue

		var neighbor_height := _get_cell_height(neighbor_coord)
		if neighbor_height < best_height - 0.02:
			best_height = neighbor_height
			best_neighbor = neighbor_coord

		if neighbor_height <= current_height + RIVER_STEP_CLIMB_TOLERANCE and neighbor_height < fallback_height:
			fallback_height = neighbor_height
			fallback_neighbor = neighbor_coord

	if best_neighbor != cell_coord:
		return best_neighbor

	return fallback_neighbor


func _edges_share_vertex(edge_a: Dictionary, edge_b: Dictionary) -> bool:
	var a_start: Vector2 = edge_a.get("start", Vector2.ZERO)
	var a_end: Vector2 = edge_a.get("end", Vector2.ZERO)
	var b_start: Vector2 = edge_b.get("start", Vector2.ZERO)
	var b_end: Vector2 = edge_b.get("end", Vector2.ZERO)

	return (
		a_start.distance_to(b_start) <= 0.25
		or a_start.distance_to(b_end) <= 0.25
		or a_end.distance_to(b_start) <= 0.25
		or a_end.distance_to(b_end) <= 0.25
	)


func _is_road_connection(cell_coord: Vector2i, neighbor_coord: Vector2i) -> bool:
	if neighbor_coord == cell_coord:
		return false

	var road_chance := 0.015
	if _is_settlement_cell(cell_coord) or _is_settlement_cell(neighbor_coord):
		road_chance = 0.08
	elif _is_cultivated_cell(cell_coord) or _is_cultivated_cell(neighbor_coord):
		road_chance = 0.04

	var rng := RandomNumberGenerator.new()
	rng.seed = _get_connection_key(cell_coord, neighbor_coord).hash() + int(world_seed)
	return rng.randf() < road_chance


func _is_settlement_cell(cell_coord: Vector2i) -> bool:
	var record: CellInfoEntry = cell_data.get(cell_coord, null)
	var cell_type: int = record.cell_type if record != null else CellType.meadow
	return cell_type == CellType.town or cell_type == CellType.tower


func _is_cultivated_cell(cell_coord: Vector2i) -> bool:
	var record: CellInfoEntry = cell_data.get(cell_coord, null)
	var cell_type: int = record.cell_type if record != null else CellType.meadow
	return cell_type == CellType.farmland


func _get_connection_key(a: Vector2i, b: Vector2i) -> String:
	return world_features.get_connection_key(a, b)


func _get_cell_color(cell_type: int) -> Color:
	match cell_type:
		CellType.forest:
			return Color(0.243137, 0.47451, 0.231373, 1.0)
		CellType.meadow:
			return Color(0.6, 0.780392, 0.384314, 1.0)
		CellType.farmland:
			return Color(0.839216, 0.705882, 0.352941, 1.0)
		CellType.town:
			return Color(0.698039, 0.588235, 0.505882, 1.0)
		CellType.tower:
			return Color(0.878431, 0.847059, 0.662745, 1.0)
		_:
			return Color(0.6, 0.780392, 0.384314, 1.0)


func _get_cell_height(cell_coord: Vector2i) -> float:
	var site_position := _get_site_position(cell_coord)
	return _get_point_height(site_position, _hash_cell_coord(cell_coord) + 313)


func _get_point_height(position: Vector2, local_seed: int = 0) -> float:
	var macro_shape := sin(position.x * 0.0035 + float(world_seed % 983) * 0.01)
	macro_shape += cos(position.y * 0.003 + float(world_seed % 761) * 0.013)

	var rng := RandomNumberGenerator.new()
	if local_seed == 0:
		local_seed = int(
			abs(int(roundi(position.x * 10.0) * 92821) ^ int(roundi(position.y * 10.0) * 68917) ^ int(world_seed))
		)
	rng.seed = local_seed
	var local_variation := rng.randf_range(-POINT_HEIGHT_LOCAL_VARIATION, POINT_HEIGHT_LOCAL_VARIATION)

	return clampf(0.5 + macro_shape * 0.2 + local_variation, 0.0, 1.0)


func _get_river_flow_direction() -> Vector2:
	var base_direction := Vector2(0.8479983, 0.52999896)
	var rotation_offset := (float(abs(world_seed % 1000)) / 1000.0 - 0.5) * 0.7
	return base_direction.rotated(rotation_offset).normalized()


func _get_river_flow_potential(position: Vector2, local_seed: int = 0) -> float:
	var flow_direction := _get_river_flow_direction()
	var macro_shape := sin(position.x * 0.0016 + float(world_seed % 613) * 0.009) * RIVER_FLOW_MACRO_AMPLITUDE
	macro_shape += cos(position.y * 0.0013 + float(world_seed % 431) * 0.011) * RIVER_FLOW_MACRO_AMPLITUDE

	if local_seed == 0:
		local_seed = int(
			abs(int(roundi(position.x * 10.0) * 31211) ^ int(roundi(position.y * 10.0) * 19009) ^ int(world_seed))
		)

	var rng := RandomNumberGenerator.new()
	rng.seed = local_seed
	var local_variation := rng.randf_range(-RIVER_POTENTIAL_LOCAL_VARIATION, RIVER_POTENTIAL_LOCAL_VARIATION)
	return position.dot(flow_direction) * RIVER_FLOW_SLOPE + macro_shape + local_variation


func _update_fog_for_player_cell(center_coord: Vector2i) -> void:
	if not fog_manager.is_initialized:
		return

	if not cell_data.has(center_coord):
		return

	if center_coord == last_player_cell:
		return

	var neighbors: Array[Vector2i] = []
	var center_record: CellInfoEntry = cell_data[center_coord]
	for neighbor_coord in center_record.neighbors:
		neighbors.append(neighbor_coord)
	fog_manager.update_player_visibility(center_coord, neighbors)
	last_player_cell = center_coord


func _refresh_instanced_cells() -> void:
	for cell_coord in cell_nodes.keys():
		var cell_node: Node = cell_nodes[cell_coord]
		if not is_instance_valid(cell_node):
			continue

		var record: CellInfoEntry = cell_data.get(cell_coord, null)
		if record == null:
			continue
		var polygon: PackedVector2Array = record.polygon
		var local_polygon := PackedVector2Array()
		for point in polygon:
			local_polygon.append(point - record.position)

		cell_node.call(
			"apply_cell",
			record,
			local_polygon,
			_get_cell_color(record.cell_type),
			fog_manager.get_fog_color(cell_coord)
		)


func _log_generation_debug(
		center_coord: Vector2i,
		active_coords: Array[Vector2i],
		feature_coords: Array[Vector2i],
		generation_usec: int,
		feature_rebuild_usec: int,
		refresh_usec: int,
		cull_usec: int,
		total_usec: int
) -> void:
	if not ENABLE_WORLD_DEBUG_LOGS:
		return

	debug_state.update_index += 1
	var visible_summary := _summarize_visible_features(active_coords)
	print(
		"[world_manager] update=%s center=%s active=%s feature=%s records=%s nodes=%s"
		% [
			debug_state.update_index,
			str(center_coord),
			active_coords.size(),
			feature_coords.size(),
			cell_data.size(),
			cell_nodes.size(),
		]
	)
	print(
		"[world_manager] timings_ms generate=%.2f rebuild=%.2f refresh=%.2f cull=%.2f total=%.2f"
		% [
			float(generation_usec) / 1000.0,
			float(feature_rebuild_usec) / 1000.0,
			float(refresh_usec) / 1000.0,
			float(cull_usec) / 1000.0,
			float(total_usec) / 1000.0,
		]
	)
	print(
		"[world_manager] rebuild_ms adjacency=%.2f edge_build=%.2f road=%.2f river=%.2f assign=%.2f adjacency_links=%s avg_neighbors=%.2f max_neighbors=%s graph_edges=%s graph_vertices=%s"
		% [
			float(debug_state.rebuild_adjacency_usec) / 1000.0,
			float(debug_state.rebuild_edge_build_usec) / 1000.0,
			float(debug_state.rebuild_road_usec) / 1000.0,
			float(debug_state.rebuild_river_usec) / 1000.0,
			float(debug_state.rebuild_feature_assign_usec) / 1000.0,
			debug_state.adjacency_unique_links,
			debug_state.adjacency_avg_neighbors,
			debug_state.adjacency_max_neighbors,
			debug_state.connection_graph_edges,
			debug_state.connection_graph_vertices,
		]
	)
	print(
		"[world_manager] shared_edges requests=%s matches=%s failures=%s visible_cells_without_edges=%s visible_roads=%s visible_rivers=%s"
		% [
			debug_state.shared_edge_requests,
			debug_state.shared_edge_matches,
			debug_state.shared_edge_failures,
			visible_summary["cells_without_edges"],
			visible_summary["road_connections"],
			visible_summary["river_connections"],
		]
	)
	print(
		"[world_manager] reciprocity checks=%s missing=%s feature_mismatches=%s geometry_mismatches=%s"
		% [
			visible_summary["reciprocal_checks"],
			visible_summary["reciprocal_missing"],
			visible_summary["reciprocal_feature_mismatches"],
			visible_summary["reciprocal_geometry_mismatches"],
		]
	)
	print(
		"[world_manager] road_builder requests=%s built=%s unique_edges=%s"
		% [
			debug_state.road_path_requests,
			debug_state.road_paths_built,
			debug_state.road_edge_count,
		]
	)
	print(
		"[world_manager] roads cells=%s passthrough=%s dead_ends=%s boundary_dead_ends=%s components=%s largest_component=%s endpoints=%s boundary_connections=%s"
		% [
			visible_summary["road_cells"],
			visible_summary["road_passthrough_cells"],
			visible_summary["road_dead_end_cells"],
			visible_summary["road_boundary_dead_end_cells"],
			visible_summary["road_components"],
			visible_summary["road_largest_component"],
			visible_summary["road_endpoint_cells"],
			visible_summary["road_boundary_connections"],
		]
	)
	print(
		"[world_manager] rivers source_checks=%s candidates=%s sources=%s unique_edges=%s longest_path=%s stops(no_step=%s loop=%s merged=%s)"
		% [
			debug_state.river_source_checks,
			debug_state.river_source_candidates,
			debug_state.river_sources_selected,
			debug_state.river_edge_count,
			debug_state.river_longest_path,
			debug_state.river_stop_no_step,
			debug_state.river_stop_loop,
			debug_state.river_stop_merged,
		]
	)
	print(
		"[world_manager] rivers cells=%s passthrough=%s dead_ends=%s boundary_dead_ends=%s components=%s largest_component=%s endpoints=%s boundary_connections=%s"
		% [
			visible_summary["river_cells"],
			visible_summary["river_passthrough_cells"],
			visible_summary["river_dead_end_cells"],
			visible_summary["river_boundary_dead_end_cells"],
			visible_summary["river_components"],
			visible_summary["river_largest_component"],
			visible_summary["river_endpoint_cells"],
			visible_summary["river_boundary_connections"],
		]
	)
	if not debug_state.missing_edge_examples.is_empty():
		print("[world_manager] shared_edge_failure_examples=%s" % str(debug_state.missing_edge_examples))
	if not visible_summary["reciprocal_missing_examples"].is_empty():
		print("[world_manager] reciprocal_missing_examples=%s" % str(visible_summary["reciprocal_missing_examples"]))
	if not visible_summary["reciprocal_feature_examples"].is_empty():
		print("[world_manager] reciprocal_feature_examples=%s" % str(visible_summary["reciprocal_feature_examples"]))
	if not visible_summary["reciprocal_geometry_examples"].is_empty():
		print("[world_manager] reciprocal_geometry_examples=%s" % str(visible_summary["reciprocal_geometry_examples"]))
	if not visible_summary["road_dead_end_examples"].is_empty():
		print("[world_manager] road_dead_end_examples=%s" % str(visible_summary["road_dead_end_examples"]))
	if not visible_summary["river_dead_end_examples"].is_empty():
		print("[world_manager] river_dead_end_examples=%s" % str(visible_summary["river_dead_end_examples"]))


func _summarize_visible_features(active_coords: Array[Vector2i]) -> Dictionary:
	var cells_without_edges := 0
	for cell_coord in active_coords:
		var record: CellInfoEntry = cell_data.get(cell_coord, null)
		var edges: Array = record.edges if record != null else []
		if edges.is_empty():
			cells_without_edges += 1

	var road_summary := _summarize_feature_network(active_coords, EdgeFeature.road)
	var river_summary := _summarize_feature_network(active_coords, EdgeFeature.river)
	var reciprocity_summary := _inspect_visible_edge_symmetry(active_coords)
	return {
		"cells_without_edges": cells_without_edges,
		"road_connections": road_summary["connections"],
		"river_connections": river_summary["connections"],
		"road_cells": road_summary["cells"],
		"road_passthrough_cells": road_summary["passthrough_cells"],
		"road_dead_end_cells": road_summary["dead_end_cells"],
		"road_boundary_dead_end_cells": road_summary["boundary_dead_end_cells"],
		"road_components": road_summary["components"],
		"road_largest_component": road_summary["largest_component"],
		"road_endpoint_cells": road_summary["endpoint_cells"],
		"road_boundary_connections": road_summary["boundary_connections"],
		"road_dead_end_examples": road_summary["dead_end_examples"],
		"river_cells": river_summary["cells"],
		"river_passthrough_cells": river_summary["passthrough_cells"],
		"river_dead_end_cells": river_summary["dead_end_cells"],
		"river_boundary_dead_end_cells": river_summary["boundary_dead_end_cells"],
		"river_components": river_summary["components"],
		"river_largest_component": river_summary["largest_component"],
		"river_endpoint_cells": river_summary["endpoint_cells"],
		"river_boundary_connections": river_summary["boundary_connections"],
		"river_dead_end_examples": river_summary["dead_end_examples"],
		"reciprocal_checks": reciprocity_summary["checks"],
		"reciprocal_missing": reciprocity_summary["missing"],
		"reciprocal_feature_mismatches": reciprocity_summary["feature_mismatches"],
		"reciprocal_geometry_mismatches": reciprocity_summary["geometry_mismatches"],
		"reciprocal_missing_examples": reciprocity_summary["missing_examples"],
		"reciprocal_feature_examples": reciprocity_summary["feature_examples"],
		"reciprocal_geometry_examples": reciprocity_summary["geometry_examples"],
	}


func _summarize_feature_network(active_coords: Array[Vector2i], feature_type: int) -> Dictionary:
	var active_lookup: Dictionary = {}
	var feature_edge_counts: Dictionary = {}
	var graph: Dictionary = {}
	var connections: Dictionary = {}
	var boundary_connections: Dictionary = {}
	var feature_cells := 0
	var passthrough_cells := 0
	var dead_end_cells := 0
	var boundary_dead_end_cells := 0
	var endpoint_cells := 0
	var largest_component := 0
	var components := 0
	var dead_end_examples: Array[String] = []

	for cell_coord in active_coords:
		active_lookup[cell_coord] = true
		graph[cell_coord] = {}

	for cell_coord in active_coords:
		var feature_edge_count := 0
		var boundary_edge_count := 0
		var record: CellInfoEntry = cell_data.get(cell_coord, null)
		if record == null:
			continue

		for edge in record.edges:
			if edge.get("feature", EdgeFeature.none) != feature_type:
				continue

			feature_edge_count += 1
			var neighbor_coord: Vector2i = edge.get("neighbor", cell_coord)
			var connection_key := _get_connection_key(cell_coord, neighbor_coord)

			if active_lookup.has(neighbor_coord):
				connections[connection_key] = [cell_coord, neighbor_coord]
				graph[cell_coord][neighbor_coord] = true
			else:
				boundary_connections[connection_key] = true
				boundary_edge_count += 1

		feature_edge_counts[cell_coord] = feature_edge_count
		if feature_edge_count == 0:
			continue

		feature_cells += 1
		if feature_edge_count >= 2:
			passthrough_cells += 1
		elif feature_edge_count == 1:
			dead_end_cells += 1
			if boundary_edge_count == 1:
				boundary_dead_end_cells += 1
			_record_debug_example(dead_end_examples, str(cell_coord))

	for cell_coord in active_coords:
		if feature_edge_counts.get(cell_coord, 0) <= 0:
			continue
		if graph.get(cell_coord, {}).size() == 1:
			endpoint_cells += 1

	var visited: Dictionary = {}
	for cell_coord in active_coords:
		if feature_edge_counts.get(cell_coord, 0) <= 0 or visited.has(cell_coord):
			continue

		components += 1
		var stack: Array[Vector2i] = [cell_coord]
		var component_cells := 0
		while not stack.is_empty():
			var current_coord: Vector2i = stack.pop_back()
			if visited.has(current_coord):
				continue

			visited[current_coord] = true
			component_cells += 1
			for neighbor_coord in graph.get(current_coord, {}).keys():
				if visited.has(neighbor_coord):
					continue
				stack.append(neighbor_coord)

		largest_component = maxi(largest_component, component_cells)

	return {
		"connections": connections.size(),
		"boundary_connections": boundary_connections.size(),
		"cells": feature_cells,
		"passthrough_cells": passthrough_cells,
		"dead_end_cells": dead_end_cells,
		"boundary_dead_end_cells": boundary_dead_end_cells,
		"components": components,
		"largest_component": largest_component,
		"endpoint_cells": endpoint_cells,
		"dead_end_examples": dead_end_examples,
	}


func _inspect_visible_edge_symmetry(active_coords: Array[Vector2i]) -> Dictionary:
	var seen_connections: Dictionary = {}
	var checks := 0
	var missing := 0
	var feature_mismatches := 0
	var geometry_mismatches := 0
	var missing_examples: Array[String] = []
	var feature_examples: Array[String] = []
	var geometry_examples: Array[String] = []

	for cell_coord in active_coords:
		var record: CellInfoEntry = cell_data.get(cell_coord, null)
		if record == null:
			continue
		for edge in record.edges:
			var neighbor_coord: Vector2i = edge.get("neighbor", cell_coord)
			var connection_key := _get_connection_key(cell_coord, neighbor_coord)
			if seen_connections.has(connection_key):
				continue

			seen_connections[connection_key] = true
			checks += 1
			var neighbor_record: CellInfoEntry = cell_data.get(neighbor_coord, null)
			var reverse_edge := _find_edge_to_neighbor(neighbor_record.edges if neighbor_record != null else [], cell_coord)
			if reverse_edge.is_empty():
				missing += 1
				_record_debug_example(missing_examples, "%s<->%s" % [str(cell_coord), str(neighbor_coord)])
				continue

			if edge.get("feature", EdgeFeature.none) != reverse_edge.get("feature", EdgeFeature.none):
				feature_mismatches += 1
				_record_debug_example(feature_examples, "%s<->%s" % [str(cell_coord), str(neighbor_coord)])

			if not _edge_geometry_matches(edge, reverse_edge):
				geometry_mismatches += 1
				_record_debug_example(geometry_examples, "%s<->%s" % [str(cell_coord), str(neighbor_coord)])

	return {
		"checks": checks,
		"missing": missing,
		"feature_mismatches": feature_mismatches,
		"geometry_mismatches": geometry_mismatches,
		"missing_examples": missing_examples,
		"feature_examples": feature_examples,
		"geometry_examples": geometry_examples,
	}


func _find_edge_to_neighbor(edges: Array, neighbor_coord: Vector2i) -> Dictionary:
	return world_features.find_edge_to_neighbor(edges, neighbor_coord)


func _edge_geometry_matches(edge_a: Dictionary, edge_b: Dictionary) -> bool:
	return _segments_match(
		edge_a.get("start", Vector2.ZERO),
		edge_a.get("end", Vector2.ZERO),
		edge_b.get("start", Vector2.ZERO),
		edge_b.get("end", Vector2.ZERO)
	)
