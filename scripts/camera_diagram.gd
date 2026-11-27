extends Control

@export var scale_factor := 0.4
@onready var scene_map_label = %SceneMapLabel
@onready var main = get_tree().root.find_child("Main", true, false)

var settings:
	get:
		return main.settings
		
var current_fov = 40
var camera_distance = 100
var subject_position = Vector2.ZERO
var key_angle = 45.0
var fill_angle = 135.0
var rim_angle = 180.0
var camera_direction = Vector2.UP

var key_distance = 4.0
var fill_distance = 3.0
var rim_distance = 5.0

var show_key_light := true
var show_fill_light := false
var show_rim_light := false

func _ready():
	queue_redraw()

func _draw():
	#var camera_distance = size.y * 0.25
	update_label()

	subject_position = Vector2 (
		size.x / 2,
		size.y / 10
	)

	var camera_position = Vector2 (
		subject_position.x + settings.camera_x_offset * 20 * scale_factor,
		subject_position.y + camera_distance
	)
	
	var camera_direction: Vector2
	
	if settings.auto_look_at:
		camera_direction = (
			subject_position - camera_position).normalized()
	else:
		camera_direction = Vector2.UP.rotated(
			deg_to_rad(-settings.camera_yaw))

	var cone_length = 250.0 * scale_factor
	var half_angle = deg_to_rad(current_fov / 2.0)
	var left_dir = camera_direction.rotated(-half_angle)
	var right_dir = camera_direction.rotated(half_angle)
	var top_point = camera_position + left_dir * cone_length
	var bottom_point = camera_position + right_dir * cone_length

	draw_circle(
	camera_position,
	8 * scale_factor,
	Color.YELLOW
)

	draw_line(
		camera_position,
		top_point,
		Color("#4DA6FF"),
		4 * scale_factor
	)

	draw_line(
		camera_position,
		bottom_point,
		Color("#4DA6FF"),
		4 * scale_factor
	)
	
	draw_circle(
	subject_position,
	10 * scale_factor,
	Color.RED
)

	draw_colored_polygon(
		PackedVector2Array([
			camera_position,
			top_point,
			bottom_point
		]),
		Color(0.30, 0.65, 1.0, 0.2),
	)
		

	if show_key_light:
		draw_light(
			key_angle,
			key_distance,
			Color.YELLOW,
			settings.key_pan
		)

	if show_fill_light:
		draw_light(
			fill_angle,
			fill_distance,
			Color.CYAN,
			settings.fill_pan
		)

	if show_rim_light:
		draw_light(
			rim_angle,
			rim_distance,
			Color.MAGENTA,
			settings.rim_pan
		)


func update_label():

	scene_map_label.text = (
		"FOV: "
		+ str(round(current_fov))
		+ "°"
		+ "\nDistance: "
		+ str(snapped(settings.camera_distance, 0.1))
		+ "m"
		+ "\nLights: "
		+ ("Auto Orient" if settings.auto_orient_lights else "Manual Orient"
		)
	)

func draw_light(
	light_angle,
	light_distance,
	color,
	light_pan
):

	var angle_rad = deg_to_rad(light_angle)

	var light_position = subject_position + Vector2(
		cos(angle_rad) * light_distance * 40 * scale_factor,
		sin(angle_rad) * light_distance * 40 * scale_factor
	)
	
	var direction: Vector2
	var base_direction = (subject_position - light_position).normalized()
	
	if settings.auto_orient_lights:
		direction = base_direction
	else:
		# Manual pan is a world angle, as main.gd turns the fixture: 0 faces
		# away from the camera (up the diagram), the same rule as camera_yaw.
		direction = Vector2.UP.rotated(deg_to_rad(-light_pan))

	var cone_length = 40.0 * scale_factor
	var cone_width = 20.0 * scale_factor

	var perpendicular = Vector2(
		-direction.y,
		direction.x
	)

	var left = light_position + perpendicular * cone_width
	var right = light_position - perpendicular * cone_width
	var tip = light_position + direction * cone_length

	draw_line(
		light_position,
		light_position + direction * 80 * scale_factor,
		color,
		2 * scale_factor
	)

	draw_colored_polygon(
		PackedVector2Array([
			left,
			right,
			tip
		]),
		color
	)

	draw_circle(
		light_position,
		6 * scale_factor,
		color
	)
