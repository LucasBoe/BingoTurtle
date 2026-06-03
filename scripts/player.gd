extends CharacterBody2D

const MAX_SPEED := 260.0
const ACCELERATION := 1200.0
const DECELERATION := 1600.0
const SPRITE_SIZE := 24
const BORDER_THICKNESS := 2

@onready var sprite_2d: Sprite2D = $Sprite2D
@onready var camera_2d: Camera2D = $Camera2D


func _ready() -> void:
	if sprite_2d.texture == null:
		sprite_2d.texture = _build_default_texture()

	camera_2d.enabled = true
	entity_manager.call_deferred("register_player", self)


func _exit_tree() -> void:
	entity_manager.unregister_player(self)


func _physics_process(delta: float) -> void:
	if not game_manager.is_gameplay_ready():
		velocity = Vector2.ZERO
		return

	var input_direction := _get_input_direction()
	var target_velocity := input_direction * MAX_SPEED
	var acceleration := ACCELERATION if input_direction != Vector2.ZERO else DECELERATION

	velocity = velocity.move_toward(target_velocity, acceleration * delta)
	velocity = world_query.resolve_entity_velocity(global_position, velocity, delta)
	move_and_slide()


func _get_input_direction() -> Vector2:
	var horizontal := int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A))
	var vertical := int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
	return Vector2(horizontal, vertical).normalized()


func _build_default_texture() -> Texture2D:
	var image := Image.create(SPRITE_SIZE, SPRITE_SIZE, false, Image.FORMAT_RGBA8)
	var fill_color := Color(0.941176, 0.878431, 0.486275, 1.0)
	var border_color := Color(0.180392, 0.25098, 0.141176, 1.0)

	image.fill(fill_color)
	for x in range(SPRITE_SIZE):
		for y in range(SPRITE_SIZE):
			if x < BORDER_THICKNESS \
					or y < BORDER_THICKNESS \
					or x >= SPRITE_SIZE - BORDER_THICKNESS \
					or y >= SPRITE_SIZE - BORDER_THICKNESS:
				image.set_pixel(x, y, border_color)

	return ImageTexture.create_from_image(image)
