extends Node

var collected_resources: Dictionary = {}


func reset_resources() -> void:
	collected_resources.clear()


func add_resource(resource_id: StringName, amount: int = 1) -> void:
	collected_resources[resource_id] = get_resource_amount(resource_id) + amount


func get_resource_amount(resource_id: StringName) -> int:
	return collected_resources.get(resource_id, 0)


func has_resource(resource_id: StringName, amount: int = 1) -> bool:
	return get_resource_amount(resource_id) >= amount
