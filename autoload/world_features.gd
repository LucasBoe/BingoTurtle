extends Node

const CellInfoEntry = preload("res://scripts/cell_info_entry.gd")


func finalize_edge_features(feature_coords: Array[Vector2i]) -> void:
	var stats_start_usec := Time.get_ticks_usec()
	capture_adjacency_debug_stats(feature_coords)
	var after_stats_usec := Time.get_ticks_usec()
	var connection_graph := build_connection_graph(feature_coords)
	var road_edges := build_road_network(feature_coords, connection_graph)
	var after_road_usec := Time.get_ticks_usec()
	var river_edges := build_river_network(connection_graph)
	var after_river_usec := Time.get_ticks_usec()

	for cell_coord in feature_coords:
		var record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
		if record == null:
			continue
		var updated_edges: Array[Dictionary] = []

		for edge in record.edges:
			var edge_copy: Dictionary = edge.duplicate()
			var neighbor_coord: Vector2i = edge_copy.get("neighbor", cell_coord)
			var edge_key := get_connection_key(cell_coord, neighbor_coord)

			if river_edges.has(edge_key):
				edge_copy["feature"] = world_manager.EdgeFeature.river
			elif road_edges.has(edge_key):
				edge_copy["feature"] = world_manager.EdgeFeature.road
			else:
				edge_copy["feature"] = world_manager.EdgeFeature.none

			updated_edges.append(edge_copy)

		record.edges = updated_edges
		world_manager.cell_data[cell_coord] = record

	repair_feature_edge_reciprocity(feature_coords)

	var after_feature_assign_usec := Time.get_ticks_usec()
	world_manager.debug_state.rebuild_adjacency_usec = after_stats_usec - stats_start_usec
	world_manager.debug_state.rebuild_road_usec = after_road_usec - after_stats_usec
	world_manager.debug_state.rebuild_river_usec = after_river_usec - after_road_usec
	world_manager.debug_state.rebuild_feature_assign_usec = after_feature_assign_usec - after_river_usec


func repair_feature_edge_reciprocity(feature_coords: Array[Vector2i]) -> void:
	var feature_lookup: Dictionary = {}
	for cell_coord in feature_coords:
		feature_lookup[cell_coord] = true

	for cell_coord in feature_coords:
		var record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
		if record == null:
			continue
		var polygon: PackedVector2Array = record.polygon
		for edge in record.edges:
			var neighbor_coord: Vector2i = edge.get("neighbor", cell_coord)
			if not feature_lookup.has(neighbor_coord):
				continue

			var neighbor_record: CellInfoEntry = world_manager.cell_data.get(neighbor_coord, null)
			if neighbor_record == null:
				continue
			if not find_edge_to_neighbor(neighbor_record.edges, cell_coord).is_empty():
				continue

			var neighbor_polygon: PackedVector2Array = neighbor_record.polygon
			var shared_segment := world_manager._get_shared_edge_segment(polygon, neighbor_polygon)
			if shared_segment.is_empty():
				continue

			var neighbor_edges: Array[Dictionary] = neighbor_record.edges
			neighbor_edges.append({
				"start": shared_segment[0],
				"end": shared_segment[1],
				"neighbor": cell_coord,
				"feature": edge.get("feature", world_manager.EdgeFeature.none),
			})
			neighbor_record.edges = neighbor_edges
			var neighbor_neighbors: Array[Vector2i] = neighbor_record.neighbors
			if neighbor_neighbors.find(cell_coord) == -1:
				neighbor_neighbors.append(cell_coord)
			neighbor_record.neighbors = neighbor_neighbors
			world_manager.cell_data[neighbor_coord] = neighbor_record


func capture_adjacency_debug_stats(feature_coords: Array[Vector2i]) -> void:
	var total_neighbor_refs := 0
	var max_neighbors := 0

	for cell_coord in feature_coords:
		var record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
		var neighbor_count := record.neighbors.size() if record != null else 0
		total_neighbor_refs += neighbor_count
		max_neighbors = maxi(max_neighbors, neighbor_count)

	world_manager.debug_state.adjacency_unique_links = total_neighbor_refs / 2
	world_manager.debug_state.adjacency_max_neighbors = max_neighbors
	world_manager.debug_state.adjacency_avg_neighbors = float(total_neighbor_refs) / float(maxi(1, feature_coords.size()))


func build_connection_graph(feature_coords: Array[Vector2i]) -> Dictionary:
	var connections: Dictionary = {}
	var cell_connections: Dictionary = {}
	var vertex_positions: Dictionary = {}
	var vertex_connections: Dictionary = {}
	var connection_adjacency: Dictionary = {}
	var vertex_adjacency: Dictionary = {}

	for cell_coord in feature_coords:
		cell_connections[cell_coord] = []
		var record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
		if record == null:
			continue
		for edge in record.edges:
			var neighbor_coord: Vector2i = edge.get("neighbor", cell_coord)
			var connection_key := get_connection_key(cell_coord, neighbor_coord)
			var connection: Dictionary = connections.get(connection_key, {
				"start": edge.get("start", Vector2.ZERO),
				"end": edge.get("end", Vector2.ZERO),
				"cells": [],
			})
			var cells: Array = connection.get("cells", [])
			if cells.find(cell_coord) == -1:
				cells.append(cell_coord)
			connection["cells"] = cells
			connection["start"] = edge.get("start", Vector2.ZERO)
			connection["end"] = edge.get("end", Vector2.ZERO)
			connections[connection_key] = connection

			var cell_keys: Array = cell_connections.get(cell_coord, [])
			if cell_keys.find(connection_key) == -1:
				cell_keys.append(connection_key)
			cell_connections[cell_coord] = cell_keys

	for connection_key in connections.keys():
		var connection: Dictionary = connections[connection_key]
		var start: Vector2 = connection.get("start", Vector2.ZERO)
		var end: Vector2 = connection.get("end", Vector2.ZERO)
		var start_key := _get_vertex_key(start)
		var end_key := _get_vertex_key(end)
		connection["start_key"] = start_key
		connection["end_key"] = end_key
		connection["midpoint"] = start.lerp(end, 0.5)
		connection["length"] = start.distance_to(end)
		connections[connection_key] = connection
		connection_adjacency[connection_key] = {}

		vertex_positions[start_key] = start
		vertex_positions[end_key] = end

		if not vertex_connections.has(start_key):
			vertex_connections[start_key] = []
		if not vertex_connections.has(end_key):
			vertex_connections[end_key] = []
		var start_connections: Array = vertex_connections[start_key]
		if start_connections.find(connection_key) == -1:
			start_connections.append(connection_key)
		vertex_connections[start_key] = start_connections
		var end_connections: Array = vertex_connections[end_key]
		if end_connections.find(connection_key) == -1:
			end_connections.append(connection_key)
		vertex_connections[end_key] = end_connections

		if not vertex_adjacency.has(start_key):
			vertex_adjacency[start_key] = []
		if not vertex_adjacency.has(end_key):
			vertex_adjacency[end_key] = []
		var start_neighbors: Array = vertex_adjacency[start_key]
		start_neighbors.append({"connection": connection_key, "vertex": end_key})
		vertex_adjacency[start_key] = start_neighbors
		var end_neighbors: Array = vertex_adjacency[end_key]
		end_neighbors.append({"connection": connection_key, "vertex": start_key})
		vertex_adjacency[end_key] = end_neighbors

	for vertex_key in vertex_connections.keys():
		var incident_connections: Array = vertex_connections[vertex_key]
		for index_a in range(incident_connections.size()):
			var connection_a: String = str(incident_connections[index_a])
			for index_b in range(index_a + 1, incident_connections.size()):
				var connection_b: String = str(incident_connections[index_b])
				connection_adjacency[connection_a][connection_b] = true
				connection_adjacency[connection_b][connection_a] = true

	world_manager.debug_state.connection_graph_edges = connections.size()
	world_manager.debug_state.connection_graph_vertices = vertex_positions.size()
	return {
		"connections": connections,
		"cell_connections": cell_connections,
		"vertex_positions": vertex_positions,
		"vertex_connections": vertex_connections,
		"connection_adjacency": connection_adjacency,
		"vertex_adjacency": vertex_adjacency,
	}


func build_road_network(feature_coords: Array[Vector2i], connection_graph: Dictionary) -> Dictionary:
	var road_edges: Dictionary = {}
	var processed_pairs: Dictionary = {}
	var hub_cells := _get_road_hub_cells(feature_coords)

	for hub_cell in hub_cells:
		var nearest_hubs := _get_nearest_road_hubs(hub_cell, hub_cells, world_manager.MAX_SETTLEMENT_ROAD_LINKS)
		for neighbor_hub in nearest_hubs:
			var pair_key := get_connection_key(hub_cell, neighbor_hub)
			if processed_pairs.has(pair_key):
				continue
			processed_pairs[pair_key] = true
			_append_connection_path_for_cells(hub_cell, neighbor_hub, connection_graph, road_edges)

	world_manager.debug_state.road_edge_count = road_edges.size()
	return road_edges


func _get_road_hub_cells(feature_coords: Array[Vector2i]) -> Array[Vector2i]:
	var hubs: Array[Vector2i] = []

	for cell_coord in feature_coords:
		var record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
		var cell_type: int = record.cell_type if record != null else world_manager.CellType.meadow
		if cell_type == world_manager.CellType.tower:
			hubs.append(cell_coord)
			continue
		if cell_type != world_manager.CellType.town:
			continue

		var rng := RandomNumberGenerator.new()
		rng.seed = world_manager._hash_cell_coord(cell_coord) + 911
		if rng.randf() < world_manager.TOWN_ROAD_HUB_CHANCE:
			hubs.append(cell_coord)

	return hubs


func _get_nearest_road_hubs(cell_coord: Vector2i, hub_cells: Array[Vector2i], max_results: int) -> Array[Vector2i]:
	var nearest_hubs: Array[Vector2i] = []
	var nearest_distances: Array[float] = []
	var origin_record: CellInfoEntry = world_manager.cell_data.get(cell_coord, null)
	var origin_position: Vector2 = origin_record.position if origin_record != null else world_manager._get_site_position(cell_coord)

	for other_coord in hub_cells:
		if other_coord == cell_coord:
			continue
		var other_record: CellInfoEntry = world_manager.cell_data.get(other_coord, null)
		var other_position: Vector2 = other_record.position if other_record != null else world_manager._get_site_position(other_coord)
		var distance := origin_position.distance_to(other_position)
		if distance > world_manager.ROAD_MAX_LINK_DISTANCE:
			continue

		var inserted := false
		for index in range(nearest_distances.size()):
			if distance < nearest_distances[index]:
				nearest_hubs.insert(index, other_coord)
				nearest_distances.insert(index, distance)
				inserted = true
				break
		if not inserted:
			nearest_hubs.append(other_coord)
			nearest_distances.append(distance)

		if nearest_hubs.size() > max_results:
			nearest_hubs.resize(max_results)
			nearest_distances.resize(max_results)

	return nearest_hubs


func _append_connection_path_for_cells(
		start_cell: Vector2i,
		target_cell: Vector2i,
		connection_graph: Dictionary,
		feature_edges: Dictionary
) -> void:
	world_manager.debug_state.road_path_requests += 1
	var pair_key := get_connection_key(start_cell, target_cell)
	var path: Array[String] = []
	if world_manager.road_path_cache.has(pair_key):
		path = _stringify_array(world_manager.road_path_cache[pair_key])
	if path.is_empty():
		path = _find_connection_path_between_cells(start_cell, target_cell, connection_graph)
		if path.is_empty():
			return
		world_manager.road_path_cache[pair_key] = path.duplicate()
		world_manager.debug_state.road_paths_built += 1

	var available_connections: Dictionary = connection_graph.get("connections", {})
	if path.is_empty():
		return

	for connection_key in path:
		if not available_connections.has(connection_key):
			continue
		feature_edges[connection_key] = true


func _find_connection_path_between_cells(start_cell: Vector2i, target_cell: Vector2i, connection_graph: Dictionary) -> Array[String]:
	var cell_connections: Dictionary = connection_graph.get("cell_connections", {})
	var start_connections: Array[String] = _stringify_array(cell_connections.get(start_cell, []))
	var target_connections: Array[String] = _stringify_array(cell_connections.get(target_cell, []))
	if start_connections.is_empty() or target_connections.is_empty():
		return []

	var target_lookup: Dictionary = {}
	for connection_key in target_connections:
		target_lookup[connection_key] = true

	for connection_key in start_connections:
		if target_lookup.has(connection_key):
			return [connection_key]

	var queue: Array[String] = []
	var visited: Dictionary = {}
	var previous: Dictionary = {}
	for connection_key in start_connections:
		queue.append(connection_key)
		visited[connection_key] = true
		previous[connection_key] = ""

	var queue_index := 0
	var adjacency: Dictionary = connection_graph.get("connection_adjacency", {})
	while queue_index < queue.size():
		var current_key: String = queue[queue_index]
		queue_index += 1

		var neighbor_keys: Array[String] = _stringify_array(adjacency.get(current_key, {}).keys())
		neighbor_keys.sort()
		for neighbor_key in neighbor_keys:
			if visited.has(neighbor_key):
				continue

			visited[neighbor_key] = true
			previous[neighbor_key] = current_key
			if target_lookup.has(neighbor_key):
				return _reconstruct_connection_path(neighbor_key, previous)

			queue.append(neighbor_key)

	return []


func _reconstruct_connection_path(end_key: String, previous: Dictionary) -> Array[String]:
	var path: Array[String] = []
	var current_key := end_key
	while current_key != "":
		path.push_front(current_key)
		current_key = previous.get(current_key, "")

	return path


func build_river_network(connection_graph: Dictionary) -> Dictionary:
	var river_edges: Dictionary = {}
	var connections: Dictionary = connection_graph.get("connections", {})
	var vertex_positions: Dictionary = connection_graph.get("vertex_positions", {})
	if connections.is_empty() or vertex_positions.is_empty():
		return river_edges

	var flow_direction := world_manager._get_river_flow_direction()
	var lateral_direction := Vector2(-flow_direction.y, flow_direction.x)
	var vertex_keys: Array[String] = _stringify_array(vertex_positions.keys())
	var boundary_vertices_by_key: Dictionary = {}
	var min_flow := INF
	var max_flow := -INF
	var min_lateral := INF
	var max_lateral := -INF
	world_manager.debug_state.river_source_checks = vertex_keys.size()

	for vertex_key in vertex_keys:
		var position: Vector2 = vertex_positions.get(vertex_key, Vector2.ZERO)
		var flow_value := position.dot(flow_direction)
		var lateral_value := position.dot(lateral_direction)
		min_flow = minf(min_flow, flow_value)
		max_flow = maxf(max_flow, flow_value)
		min_lateral = minf(min_lateral, lateral_value)
		max_lateral = maxf(max_lateral, lateral_value)

	for connection_key in _stringify_array(connections.keys()):
		var connection: Dictionary = connections.get(connection_key, {})
		if connection.get("cells", []).size() >= 2:
			continue
		for vertex_field in ["start_key", "end_key"]:
			var vertex_key := str(connection.get(vertex_field, ""))
			if vertex_key == "":
				continue
			var position: Vector2 = vertex_positions.get(vertex_key, Vector2.ZERO)
			boundary_vertices_by_key[vertex_key] = {
				"vertex": vertex_key,
				"position": position,
				"flow": position.dot(flow_direction),
				"lateral": position.dot(lateral_direction),
				"height": world_manager._get_point_height(position),
			}

	var upstream_limit := min_flow + world_manager.RIVER_BOUNDARY_MARGIN
	var downstream_limit := max_flow - world_manager.RIVER_BOUNDARY_MARGIN
	var boundary_vertices: Array[Dictionary] = []
	for vertex_key in _stringify_array(boundary_vertices_by_key.keys()):
		boundary_vertices.append(boundary_vertices_by_key.get(vertex_key, {}))

	if boundary_vertices.is_empty():
		return river_edges

	var center_lateral := (min_lateral + max_lateral) * 0.5
	var center_lane_index := int(round(center_lateral / world_manager.RIVER_LANE_SPACING))
	var lane_indices: Array[int] = []
	lane_indices.append(_get_primary_river_lane_index(center_lane_index))
	world_manager.debug_state.river_source_candidates = lane_indices.size()

	for lane_index in lane_indices:
		if world_manager.debug_state.river_sources_selected >= world_manager.MAX_RIVER_SOURCES:
			break

		var lane_center := float(lane_index) * world_manager.RIVER_LANE_SPACING
		var source_info := _get_river_lane_source(boundary_vertices, lane_center, upstream_limit)
		var source_vertex := str(source_info.get("vertex", ""))
		if source_vertex == "" or _vertex_touches_existing_feature(source_vertex, river_edges, connection_graph):
			world_manager.debug_state.river_stop_no_step += 1
			continue

		var targets := _get_river_lane_targets(boundary_vertices, lane_center, source_vertex, downstream_limit)
		if targets.is_empty():
			world_manager.debug_state.river_stop_no_step += 1
			continue

		var path_result := _find_river_lane_path(source_vertex, targets, lane_center, river_edges, connection_graph)
		var path: Array[String] = path_result.get("path", [])
		if path.is_empty():
			world_manager.debug_state.river_stop_no_step += 1
			continue

		world_manager.debug_state.river_sources_selected += 1
		world_manager.debug_state.river_longest_path = maxi(world_manager.debug_state.river_longest_path, path.size())
		for connection_key in path:
			river_edges[connection_key] = true

	world_manager.debug_state.river_edge_count = river_edges.size()
	return river_edges


func _get_primary_river_lane_index(center_lane_index: int) -> int:
	if _is_river_lane_active(center_lane_index):
		return center_lane_index

	for radius in range(1, 13):
		var negative_lane := center_lane_index - radius
		if _is_river_lane_active(negative_lane):
			return negative_lane
		var positive_lane := center_lane_index + radius
		if _is_river_lane_active(positive_lane):
			return positive_lane

	return center_lane_index


func _is_river_lane_active(lane_index: int) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(world_manager.world_seed) ^ int(lane_index * 92821)
	return rng.randf() < world_manager.RIVER_LANE_SELECTION_CHANCE


func _get_river_lane_source(boundary_vertices: Array[Dictionary], lane_center: float, upstream_limit: float) -> Dictionary:
	var best_source: Dictionary = {}
	var best_score := INF

	for info in boundary_vertices:
		var flow_penalty: float = maxf(0.0, float(info.get("flow", 0.0)) - upstream_limit) / world_manager.CELL_SPACING
		var lane_offset: float = abs(float(info.get("lateral", 0.0)) - lane_center) / world_manager.RIVER_LANE_SPACING
		var score: float = flow_penalty * 4.0 + lane_offset - float(info.get("height", 0.0)) * 0.15
		if score < best_score:
			best_score = score
			best_source = info

	return best_source


func _get_river_lane_targets(
		boundary_vertices: Array[Dictionary],
		lane_center: float,
		source_vertex: String,
		downstream_limit: float
) -> Array[String]:
	var scored_targets: Array[Dictionary] = []

	for info in boundary_vertices:
		var vertex_key := str(info.get("vertex", ""))
		if vertex_key == "" or vertex_key == source_vertex:
			continue
		var lane_offset: float = abs(float(info.get("lateral", 0.0)) - lane_center)
		var downstream_penalty := maxf(0.0, downstream_limit - float(info.get("flow", 0.0))) / world_manager.CELL_SPACING
		scored_targets.append({
			"vertex": vertex_key,
			"score": downstream_penalty * 4.0 + lane_offset / world_manager.RIVER_LANE_SPACING,
		})

	scored_targets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.get("score", INF) < b.get("score", INF)
	)
	var result: Array[String] = []
	for info in scored_targets:
		result.append(str(info.get("vertex", "")))
		if result.size() >= 4:
			break
	return result


func _find_river_lane_path(
		start_vertex: String,
		target_vertices: Array[String],
		lane_center: float,
		river_edges: Dictionary,
		connection_graph: Dictionary
) -> Dictionary:
	var vertex_adjacency: Dictionary = connection_graph.get("vertex_adjacency", {})
	var vertex_positions: Dictionary = connection_graph.get("vertex_positions", {})
	var connections: Dictionary = connection_graph.get("connections", {})
	var flow_direction := world_manager._get_river_flow_direction()
	var lateral_direction := Vector2(-flow_direction.y, flow_direction.x)
	var target_lookup: Dictionary = {}
	var frontier: Array[String] = [start_vertex]
	var distances: Dictionary = {start_vertex: 0.0}
	var previous_vertex: Dictionary = {}
	var previous_connection: Dictionary = {}
	var visited: Dictionary = {}

	for vertex_key in target_vertices:
		target_lookup[vertex_key] = true

	while not frontier.is_empty():
		var current_index := 0
		var current_vertex: String = frontier[0]
		var current_distance := float(distances.get(current_vertex, INF))
		for index in range(1, frontier.size()):
			var candidate_vertex: String = frontier[index]
			var candidate_distance := float(distances.get(candidate_vertex, INF))
			if candidate_distance < current_distance:
				current_index = index
				current_vertex = candidate_vertex
				current_distance = candidate_distance
		frontier.remove_at(current_index)
		if visited.has(current_vertex):
			continue

		visited[current_vertex] = true
		if current_vertex != start_vertex and target_lookup.has(current_vertex):
			return {
				"path": _reconstruct_vertex_connection_path(current_vertex, previous_vertex, previous_connection),
				"end_vertex": current_vertex,
			}

		var current_position: Vector2 = vertex_positions.get(current_vertex, Vector2.ZERO)
		for neighbor_info in vertex_adjacency.get(current_vertex, []):
			var connection_key: String = str(neighbor_info.get("connection", ""))
			var next_vertex: String = str(neighbor_info.get("vertex", ""))
			if next_vertex == "" or visited.has(next_vertex) or river_edges.has(connection_key):
				continue

			var next_position: Vector2 = vertex_positions.get(next_vertex, current_position)
			var segment := next_position - current_position
			var flow_progress := segment.dot(flow_direction)
			if flow_progress < -world_manager.RIVER_BOUNDARY_MARGIN:
				continue

			var connection: Dictionary = connections.get(connection_key, {})
			var lateral_offset: float = abs(next_position.dot(lateral_direction) - lane_center) / world_manager.RIVER_LANE_SPACING
			var step_cost := float(connection.get("length", segment.length()))
			step_cost += maxf(0.0, -flow_progress) * world_manager.RIVER_BACKTRACK_PENALTY
			step_cost += lateral_offset * world_manager.RIVER_LATERAL_DRIFT_PENALTY * world_manager.CELL_SPACING

			var next_distance := current_distance + step_cost
			if next_distance >= float(distances.get(next_vertex, INF)):
				continue

			distances[next_vertex] = next_distance
			previous_vertex[next_vertex] = current_vertex
			previous_connection[next_vertex] = connection_key
			if frontier.find(next_vertex) == -1:
				frontier.append(next_vertex)

	return {
		"path": [],
		"end_vertex": "",
	}


func _reconstruct_vertex_connection_path(end_vertex: String, previous_vertex: Dictionary, previous_connection: Dictionary) -> Array[String]:
	var path: Array[String] = []
	var current_vertex := end_vertex
	while previous_connection.has(current_vertex):
		path.push_front(str(previous_connection.get(current_vertex, "")))
		current_vertex = str(previous_vertex.get(current_vertex, ""))

	return path


func _vertex_touches_existing_feature(vertex_key: String, feature_edges: Dictionary, connection_graph: Dictionary) -> bool:
	var vertex_connections: Dictionary = connection_graph.get("vertex_connections", {})
	for connection_key in _stringify_array(vertex_connections.get(vertex_key, [])):
		if feature_edges.has(connection_key):
			return true
	return false


func _vertex_touches_existing_feature_except(
		vertex_key: String,
		feature_edges: Dictionary,
		connection_graph: Dictionary,
		excluded_connection: String
) -> bool:
	var vertex_connections: Dictionary = connection_graph.get("vertex_connections", {})
	for connection_key in _stringify_array(vertex_connections.get(vertex_key, [])):
		if connection_key == excluded_connection:
			continue
		if feature_edges.has(connection_key):
			return true
	return false


func get_connection_key(a: Vector2i, b: Vector2i) -> String:
	if a.x > b.x or (a.x == b.x and a.y > b.y):
		var swapped := a
		a = b
		b = swapped

	return "%s:%s|%s:%s" % [a.x, a.y, b.x, b.y]


func find_edge_to_neighbor(edges: Array, neighbor_coord: Vector2i) -> Dictionary:
	for edge in edges:
		if edge.get("neighbor", neighbor_coord) == neighbor_coord:
			return edge
	return {}


func _stringify_array(values: Array) -> Array[String]:
	var result: Array[String] = []
	for value in values:
		result.append(str(value))
	return result


func _get_vertex_key(point: Vector2) -> String:
	return "%s:%s" % [roundi(point.x * 100.0), roundi(point.y * 100.0)]
