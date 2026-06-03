extends RefCounted
class_name CellInfoEntry

var cell_type := 0
var neighbors: Array[Vector2i] = []
var position := Vector2.ZERO
var polygon: PackedVector2Array = PackedVector2Array()
var edges: Array[Dictionary] = []
var edges_initialized := false


func duplicate_deep():
	var duplicate_entry = get_script().new()
	duplicate_entry.cell_type = cell_type
	duplicate_entry.neighbors = neighbors.duplicate()
	duplicate_entry.position = position
	duplicate_entry.polygon = polygon.duplicate()
	duplicate_entry.edges = edges.duplicate(true)
	duplicate_entry.edges_initialized = edges_initialized
	return duplicate_entry


func to_snapshot() -> Dictionary:
	return {
		"cell_type": cell_type,
		"neighbors": neighbors.duplicate(),
		"position": position,
		"polygon": polygon.duplicate(),
		"edges": edges.duplicate(true),
		"edges_initialized": edges_initialized,
	}
