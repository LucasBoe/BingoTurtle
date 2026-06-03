extends Node2D

const CellInfoEntry = preload("res://scripts/cell_info_entry.gd")

@onready var polygon_2d: Polygon2D = $Polygon2D
@onready var collision_polygon_2d: CollisionPolygon2D = $CollisionPolygon2D
@onready var fog_polygon_2d: Polygon2D = $FogPolygon2D
@onready var roads_root: Node2D = $Roads
@onready var rivers_root: Node2D = $Rivers


func apply_cell(
		cell_record: CellInfoEntry,
		polygon: PackedVector2Array,
		color: Color,
		fog_color: Color
) -> void:
	position = cell_record.position
	polygon_2d.polygon = polygon
	polygon_2d.color = color
	collision_polygon_2d.polygon = polygon
	fog_polygon_2d.polygon = polygon
	fog_polygon_2d.color = fog_color
	_apply_edge_lines(cell_record)


func set_fog_color(fog_color: Color) -> void:
	fog_polygon_2d.color = fog_color


func _apply_edge_lines(cell_record: CellInfoEntry) -> void:
	for child in roads_root.get_children():
		child.queue_free()
	for child in rivers_root.get_children():
		child.queue_free()

	for edge in cell_record.edges:
		var feature: int = edge["feature"]
		if feature == world_manager.EdgeFeature.none:
			continue

		var line := Line2D.new()
		line.points = PackedVector2Array([
			edge["start"] - cell_record.position,
			edge["end"] - cell_record.position,
		])
		line.antialiased = true

		if feature == world_manager.EdgeFeature.road:
			line.width = 6.0
			line.default_color = Color(0.313725, 0.203922, 0.133333, 1.0)
			roads_root.add_child(line)
		elif feature == world_manager.EdgeFeature.river:
			line.width = 10.0
			line.default_color = Color(0.156863, 0.458824, 0.823529, 1.0)
			rivers_root.add_child(line)
