extends CharacterBody2D

const MAX_SPEED := 220.0
const ACCELERATION := 1000.0
const SPRITE_SIZE := 18
const BORDER_THICKNESS := 2

var follow_target := Vector2.ZERO

@onready var sprite_2d: Sprite2D = $Sprite2D


func _ready() -> void:
	if sprite_2d.texture == null:
		sprite_2d.texture = _build_default_texture()

	entity_manager.register_npc(self)


func _exit_tree() -> void:
	entity_manager.unregister_npc(self)


func _physics_process(delta: float) -> void:
	if not game_manager.is_gameplay_ready():
		velocity = Vector2.ZERO
		return

	var direction := global_position.direction_to(follow_target)
	var distance := global_position.distance_to(follow_target)
	var target_velocity := Vector2.ZERO

	if distance > 4.0:
		target_velocity = direction * minf(MAX_SPEED, distance * 6.0)

	velocity = velocity.move_toward(target_velocity, ACCELERATION * delta)
	velocity = world_query.resolve_entity_velocity(global_position, velocity, delta)
	move_and_slide()


func set_follow_target(target_position: Vector2) -> void:
	follow_target = target_position


func _build_default_texture() -> Texture2D:
	var image := Image.create(SPRITE_SIZE, SPRITE_SIZE, false, Image.FORMAT_RGBA8)
	var fill_color := Color(0.917647, 0.505882, 0.317647, 1.0)
	var border_color := Color(0.317647, 0.14902, 0.109804, 1.0)

	image.fill(fill_color)
	for x in range(SPRITE_SIZE):
		for y in range(SPRITE_SIZE):
			if x < BORDER_THICKNESS \
					or y < BORDER_THICKNESS \
					or x >= SPRITE_SIZE - BORDER_THICKNESS \
					or y >= SPRITE_SIZE - BORDER_THICKNESS:
				image.set_pixel(x, y, border_color)

	return ImageTexture.create_from_image(image)
