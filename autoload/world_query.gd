extends Node

const POSITION_CELL_SEARCH_RADIUS := 2
const CellInfoEntry = preload("res://scripts/cell_info_entry.gd")


func resolve_entity_velocity(origin: Vector2, proposed_velocity: Vector2, delta: float) -> Vector2:
	if proposed_velocity == Vector2.ZERO or not world_manager.is_initialized:
		return proposed_velocity

	var adjusted_velocity := proposed_velocity * _get_terrain_speed_multiplier(origin)
	var destination := origin + adjusted_velocity * delta
	if world_manager.uses_precomputed_world \
			and not world_generator.is_coord_in_bounds(world_manager.world_to_cell_coord(destination)):
		return Vector2.ZERO
	if _would_cross_river(origin, destination):
		return Vector2.ZERO

	return adjusted_velocity


func get_position_debug_info(position: Vector2) -> Dictionary:
	var context := _get_cell_context_for_position(position)
	var rounded_coord: Vector2i = context.get("rounded_coord", world_manager.world_to_cell_coord(position))
	var resolved_coord: Vector2i = context.get("resolved_coord", rounded_coord)
	var rounded_record: CellInfoEntry = context.get("rounded_record", null)
	var resolved_record: CellInfoEntry = context.get("resolved_record", rounded_record)
	var rounded_type: int = rounded_record.cell_type if rounded_record != null else world_manager.CellType.meadow
	var resolved_type: int = resolved_record.cell_type if resolved_record != null else rounded_type
	return {
		"position": position,
		"rounded_coord": rounded_coord,
		"resolved_coord": resolved_coord,
		"rounded_type": _get_cell_type_name(rounded_type),
		"resolved_type": _get_cell_type_name(resolved_type),
		"speed_multiplier": context.get("speed_multiplier", 1.0),
		"lookup_source": context.get("source", "rounded"),
		"coord_mismatch": rounded_coord != resolved_coord,
		"on_road": _is_position_on_road(position),
	}


func _get_terrain_speed_multiplier(position: Vector2) -> float:
	return _get_cell_context_for_position(position).get("speed_multiplier", 1.0)


func _get_cell_context_for_position(position: Vector2) -> Dictionary:
	var rounded_coord := world_manager.world_to_cell_coord(position)
	var rounded_record := _get_or_create_cell_record(rounded_coord)
	var nearest_coord := rounded_coord
	var nearest_record := rounded_record
	var nearest_distance_squared := position.distance_squared_to(
		rounded_record.position if rounded_record != null else Vector2(rounded_coord) * world_manager.CELL_SPACING
	)

	for candidate_coord in _get_candidate_cell_coords(rounded_coord, POSITION_CELL_SEARCH_RADIUS):
		var candidate_record := _get_or_create_cell_record(candidate_coord)
		var polygon: PackedVector2Array = candidate_record.polygon if candidate_record != null else PackedVector2Array()
		if polygon.size() >= 3 and Geometry2D.is_point_in_polygon(position, polygon):
			return {
				"rounded_coord": rounded_coord,
				"rounded_record": rounded_record,
				"resolved_coord": candidate_coord,
				"resolved_record": candidate_record,
				"speed_multiplier": _get_record_speed_multiplier(candidate_record),
				"source": "polygon",
			}

		var candidate_distance_squared := position.distance_squared_to(
			candidate_record.position if candidate_record != null else Vector2(candidate_coord) * world_manager.CELL_SPACING
		)
		if candidate_distance_squared < nearest_distance_squared:
			nearest_coord = candidate_coord
			nearest_record = candidate_record
			nearest_distance_squared = candidate_distance_squared

	return {
		"rounded_coord": rounded_coord,
		"rounded_record": rounded_record,
		"resolved_coord": nearest_coord,
		"resolved_record": nearest_record,
		"speed_multiplier": _get_record_speed_multiplier(nearest_record),
		"source": "nearest_site" if nearest_coord != rounded_coord else "rounded",
	}


func _get_candidate_cell_coords(center_coord: Vector2i, radius: int) -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	for x in range(center_coord.x - radius, center_coord.x + radius + 1):
		for y in range(center_coord.y - radius, center_coord.y + radius + 1):
			coords.append(Vector2i(x, y))
	return coords


func _get_or_create_cell_record(cell_coord: Vector2i) -> CellInfoEntry:
	world_manager._ensure_cell_record(cell_coord)
	return world_manager.cell_data.get(cell_coord, null)


func _get_record_speed_multiplier(record: CellInfoEntry) -> float:
	var cell_type: int = record.cell_type if record != null else world_manager.CellType.meadow
	return world_manager.FOREST_SPEED_MULTIPLIER if cell_type == world_manager.CellType.forest else 1.0


func _get_cell_type_name(cell_type: int) -> String:
	match cell_type:
		world_manager.CellType.forest:
			return "forest"
		world_manager.CellType.meadow:
			return "meadow"
		world_manager.CellType.farmland:
			return "farmland"
		world_manager.CellType.town:
			return "town"
		world_manager.CellType.tower:
			return "tower"
		_:
			return "unknown"


func _is_position_on_road(position: Vector2) -> bool:
	var context := _get_cell_context_for_position(position)
	var checked_coords: Dictionary = {}
	for candidate_coord in [
		context.get("resolved_coord", world_manager.world_to_cell_coord(position)),
		context.get("rounded_coord", world_manager.world_to_cell_coord(position)),
	]:
		if checked_coords.has(candidate_coord):
			continue
		checked_coords[candidate_coord] = true
		var record: CellInfoEntry = _get_or_create_cell_record(candidate_coord)
		var edges: Array[Dictionary] = record.edges if record != null else []
		for edge in edges:
			if edge["feature"] != world_manager.EdgeFeature.road:
				continue
			if _distance_to_segment(position, edge["start"], edge["end"]) <= world_manager.ROAD_DETECTION_DISTANCE:
				return true
	return false


func _would_cross_river(start: Vector2, end: Vector2) -> bool:
	var relevant_coords: Dictionary = {}
	var start_context := _get_cell_context_for_position(start)
	var end_context := _get_cell_context_for_position(end)
	for cell_coord in [
		start_context.get("resolved_coord", world_manager.world_to_cell_coord(start)),
		start_context.get("rounded_coord", world_manager.world_to_cell_coord(start)),
		end_context.get("resolved_coord", world_manager.world_to_cell_coord(end)),
		end_context.get("rounded_coord", world_manager.world_to_cell_coord(end)),
	]:
		relevant_coords[cell_coord] = true

	for cell_coord in relevant_coords.keys():
		var record: CellInfoEntry = _get_or_create_cell_record(cell_coord)
		var edges: Array[Dictionary] = record.edges if record != null else []
		for edge in edges:
			if edge["feature"] != world_manager.EdgeFeature.river:
				continue
			if _segments_intersect(start, end, edge["start"], edge["end"]):
				return true

	return false


func _distance_to_segment(point: Vector2, start: Vector2, end: Vector2) -> float:
	var segment := end - start
	var segment_length_squared := segment.length_squared()
	if is_zero_approx(segment_length_squared):
		return point.distance_to(start)

	var weight := clampf((point - start).dot(segment) / segment_length_squared, 0.0, 1.0)
	return point.distance_to(start + segment * weight)


func _segments_intersect(a_start: Vector2, a_end: Vector2, b_start: Vector2, b_end: Vector2) -> bool:
	var a_direction := a_end - a_start
	var b_direction := b_end - b_start
	var denominator := a_direction.cross(b_direction)
	if is_zero_approx(denominator):
		return false

	var start_delta := b_start - a_start
	var t := start_delta.cross(b_direction) / denominator
	var u := start_delta.cross(a_direction) / denominator
	return t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0
