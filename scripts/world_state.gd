extends RefCounted
class_name WorldState

const CellInfoEntry = preload("res://scripts/cell_info_entry.gd")

var records: Dictionary = {}


func clear() -> void:
	records.clear()


func has_record(cell_coord: Vector2i) -> bool:
	return records.has(cell_coord)


func get_record(cell_coord: Vector2i) -> CellInfoEntry:
	return records.get(cell_coord, null)


func set_record(cell_coord: Vector2i, record: CellInfoEntry) -> void:
	records[cell_coord] = record


func erase_record(cell_coord: Vector2i) -> void:
	records.erase(cell_coord)


func keys() -> Array:
	return records.keys()


func size() -> int:
	return records.size()


func serialize_records() -> Dictionary:
	var snapshot: Dictionary = {}
	for cell_coord in records.keys():
		var record: CellInfoEntry = records[cell_coord]
		snapshot[cell_coord] = record.to_snapshot()
	return snapshot


func load_serialized_records(snapshot: Dictionary) -> void:
	clear()
	for cell_coord in snapshot.keys():
		var data: Dictionary = snapshot[cell_coord]
		var record := CellInfoEntry.new()
		record.cell_type = data.get("cell_type", 0)
		record.neighbors = data.get("neighbors", []).duplicate()
		record.position = data.get("position", Vector2.ZERO)
		record.polygon = data.get("polygon", PackedVector2Array())
		record.edges = data.get("edges", []).duplicate(true)
		record.edges_initialized = data.get("edges_initialized", false)
		records[cell_coord] = record
