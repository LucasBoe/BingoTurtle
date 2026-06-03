extends Node2D

const EMPTY_WORLD_CLEAR_COLOR := Color.BLACK
const WorldHUD = preload("res://scripts/world_hud.gd")

var global_state: Dictionary = {
	"is_initialized": false,
	"is_loading": false,
	"session_seed": 0,
}
@onready var world_hud: WorldHUD = get_node_or_null("world_hud") as WorldHUD


func _ready() -> void:
	if name != "main":
		return
	
	RenderingServer.set_default_clear_color(EMPTY_WORLD_CLEAR_COLOR)
	_set_loading_overlay_visible(true)
	_set_loading_overlay_progress(0.0, "Preparing startup")
	entity_manager.initialize_entities()
	call_deferred("_begin_startup_flow")


func _process(_delta: float) -> void:
	if name != "main":
		return
	_update_runtime_debug_overlay()


func initialize_managers() -> void:
	var singleton := get_node_or_null("/root/game_manager")
	if singleton and singleton != self:
		singleton.initialize_managers()
		return

	if global_state["is_initialized"]:
		return

	if global_state["session_seed"] == 0:
		global_state["session_seed"] = Time.get_unix_time_from_system()
	global_state["is_loading"] = false
	fog_manager.initialize_fog()
	world_manager.initialize_world(global_state["session_seed"])
	resource_manager.reset_resources()
	global_state["is_initialized"] = true


func reset_game_state() -> void:
	global_state["is_initialized"] = false
	global_state["is_loading"] = false
	global_state["session_seed"] = 0
	world_manager.clear_world()
	entity_manager.clear_entities()
	fog_manager.clear_fog()
	resource_manager.reset_resources()


func get_manager_status() -> Dictionary:
	return {
		"game_initialized": global_state["is_initialized"],
			"world_initialized": world_manager.is_initialized,
			"entities_initialized": entity_manager.is_initialized,
			"fog_initialized": fog_manager.is_initialized,
		}


func is_gameplay_ready() -> bool:
	var singleton := get_node_or_null("/root/game_manager")
	if singleton and singleton != self:
		return singleton.is_gameplay_ready()
	return global_state["is_initialized"] and not global_state["is_loading"]


func _begin_startup_flow() -> void:
	var singleton := get_node_or_null("/root/game_manager")
	if singleton == null:
		return

	singleton.global_state["is_initialized"] = false
	singleton.global_state["is_loading"] = true
	singleton.global_state["session_seed"] = Time.get_unix_time_from_system()
	if world_generator.progress_changed.is_connected(_on_loading_progress_changed):
		world_generator.progress_changed.disconnect(_on_loading_progress_changed)
	world_generator.progress_changed.connect(_on_loading_progress_changed)
	if world_generator.generation_completed.is_connected(_on_generation_completed):
		world_generator.generation_completed.disconnect(_on_generation_completed)
	world_generator.generation_completed.connect(_on_generation_completed, CONNECT_ONE_SHOT)
	await world_generator.generate_world_async(singleton.global_state["session_seed"])


func _on_loading_progress_changed(progress: float, status: String) -> void:
	_set_loading_overlay_progress(progress, status)


func _on_generation_completed(_seed: int) -> void:
	var singleton := get_node_or_null("/root/game_manager")
	if singleton == null:
		return

	_set_loading_overlay_progress(1.0, "Spawning world")
	await get_tree().process_frame
	singleton.initialize_managers()
	singleton.global_state["is_loading"] = false
	_set_loading_overlay_visible(false)
	if world_generator.progress_changed.is_connected(_on_loading_progress_changed):
		world_generator.progress_changed.disconnect(_on_loading_progress_changed)


func _set_loading_overlay_visible(is_visible: bool) -> void:
	if is_instance_valid(world_hud):
		world_hud.set_loading_visible(is_visible)


func _set_loading_overlay_progress(progress: float, status: String) -> void:
	if is_instance_valid(world_hud):
		world_hud.set_loading_progress(progress, status)


func _update_runtime_debug_overlay() -> void:
	if not is_instance_valid(world_hud):
		return
	if global_state["is_loading"]:
		world_hud.set_runtime_debug_text("Loading world...")
		return
	if not is_gameplay_ready():
		world_hud.set_runtime_debug_text("Waiting for gameplay...")
		return
	if not (entity_manager.player is Node2D):
		world_hud.set_runtime_debug_text("Waiting for player...")
		return
	
	var info := world_query.get_position_debug_info(entity_manager.player.global_position)
	var position: Vector2 = info.get("position", Vector2.ZERO)
	var rounded_coord: Vector2i = info.get("rounded_coord", Vector2i.ZERO)
	var resolved_coord: Vector2i = info.get("resolved_coord", rounded_coord)
	var mismatch_text := "yes" if info.get("coord_mismatch", false) else "no"
	var on_road_text := "yes" if info.get("on_road", false) else "no"
	world_hud.set_runtime_debug_text("\n".join([
		"pos: (%.1f, %.1f)" % [position.x, position.y],
		"rounded: %s type=%s" % [rounded_coord, info.get("rounded_type", "unknown")],
		"resolved: %s type=%s" % [resolved_coord, info.get("resolved_type", "unknown")],
		"lookup: %s mismatch=%s" % [info.get("lookup_source", "rounded"), mismatch_text],
		"speed: x%.2f road=%s" % [info.get("speed_multiplier", 1.0), on_road_text],
	]))
