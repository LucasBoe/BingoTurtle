extends Node

const FOLLOWER_NPC_SCENE: PackedScene = preload("res://scenes/follower_npc.tscn")
const FOLLOWER_COUNT := 3
const FOLLOWER_DELAY_POINTS := 2
const PATH_POINT_MIN_DISTANCE := 14.0
const MAX_PATH_POINTS := 240
const FOLLOWER_SPAWN_OFFSET := 18.0

var is_initialized := false
var player: Node = null
var npcs: Array[Node] = []
var player_path_points: Array[Vector2] = []
var followers_root: Node2D = null


func _physics_process(_delta: float) -> void:
	if not is_initialized:
		return

	if not is_instance_valid(player) or not player is Node2D:
		return

	_ensure_path_point(player.global_position)
	_update_followers()


func initialize_entities() -> void:
	_clear_followers()
	player = null
	npcs.clear()
	player_path_points.clear()
	is_initialized = true
	set_physics_process(true)


func register_player(player_node: Node) -> void:
	player = player_node
	player_path_points.clear()
	if player is Node2D:
		player_path_points.append(player.global_position)
	_ensure_followers_root()
	_spawn_followers()


func unregister_player(player_node: Node) -> void:
	if player == player_node:
		player = null
		player_path_points.clear()


func register_npc(npc_node: Node) -> void:
	if not npcs.has(npc_node):
		npcs.append(npc_node)


func unregister_npc(npc_node: Node) -> void:
	npcs.erase(npc_node)


func clear_entities() -> void:
	_clear_followers()
	player = null
	npcs.clear()
	player_path_points.clear()
	is_initialized = false
	set_physics_process(false)


func _ensure_path_point(position: Vector2) -> void:
	if player_path_points.is_empty():
		player_path_points.append(position)
		return

	if player_path_points[-1].distance_to(position) < PATH_POINT_MIN_DISTANCE:
		return

	player_path_points.append(position)
	while player_path_points.size() > MAX_PATH_POINTS:
		player_path_points.remove_at(0)


func _update_followers() -> void:
	for index in npcs.size():
		var follower := npcs[index]
		if not is_instance_valid(follower):
			continue

		var history_index := maxi(
			0,
			player_path_points.size() - 1 - ((index + 1) * FOLLOWER_DELAY_POINTS)
		)
		var target_position := player_path_points[history_index]
		follower.call("set_follow_target", target_position)


func _spawn_followers() -> void:
	if not is_instance_valid(player):
		return

	if not npcs.is_empty():
		return

	_ensure_followers_root()
	if not is_instance_valid(followers_root):
		return

	for index in range(FOLLOWER_COUNT):
		var follower: CharacterBody2D = FOLLOWER_NPC_SCENE.instantiate()
		follower.name = "follower_npc_%s" % index
		if player is Node2D:
			follower.global_position = player.global_position + Vector2(
				0.0,
				FOLLOWER_SPAWN_OFFSET * float(index + 1)
			)
		followers_root.add_child(follower)


func _ensure_followers_root() -> void:
	var current_scene := get_tree().current_scene
	if current_scene == null:
		return

	if is_instance_valid(followers_root) and followers_root.get_parent() == current_scene:
		return

	if is_instance_valid(followers_root):
		followers_root.queue_free()

	followers_root = Node2D.new()
	followers_root.name = "followers_root"
	current_scene.add_child(followers_root)


func _clear_followers() -> void:
	for npc in npcs:
		if is_instance_valid(npc):
			npc.queue_free()
	npcs.clear()

	if is_instance_valid(followers_root):
		followers_root.queue_free()
	followers_root = null
