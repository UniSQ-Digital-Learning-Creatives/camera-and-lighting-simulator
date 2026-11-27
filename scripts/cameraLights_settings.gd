extends Resource
class_name CinemaSettings

#Subject and Background
@export_group("Background")
@export var background_distance := 2.0 # subject well off the backdrop, so her shadow falls out of frame
# Backdrop and floor material: 0 grey, 1 white, 2 brick, 3 dappled.
@export_enum("Grey", "White", "Brick", "Dappled") var background_material := 1

# Camera
@export_group("Camera")
@export var camera_distance := 5.0
@export var camera_height := 1.63
@export var camera_x_offset := 0.0
@export var camera_yaw := 0.0
@export var camera_pitch := 0.0
@export var camera_roll := 0.0
@export var auto_look_at := true
@export var auto_orient_lights := true

# Lens
@export_group("Lens")
@export var sensor_name := "Full Frame"
@export var sensor_width := 36.0
@export var focal_length := 50.0

# Exposure
@export_group("Exposure")
# The defaults are a cinema camera's: 24 fps with a 180° shutter (1/48 s), at
# the ISO 800 most cinema cameras are rated at, and f/4. The lights are set
# for this (see exposure_controller.gd).
@export var aperture := 4.0
@export var shutter_speed := 1.0 / 48.0
## Set the shutter as an angle (the cinema way) instead of a speed. Either
## way shutter_speed holds the exposure time; see SHUTTER_ANGLES.
@export var use_shutter_angle := true
@export var iso := 800
@export var white_balance := 5600.0
## Scales the sensor noise everywhere, 1 being the physical model (see
## exposure_controller.gd); "Exaggerate noise" multiplies on top of it. A
## calibration rather than part of a shot: tune it in data/default_settings.tres,
## and loading a preset keeps that value (main.load_preset).
@export_range(0.0, 4.0, 0.01, "or_greater") var baseline_noise_multiplier := 1.0
@export var exaggerate_noise := false # teaching aid: 8x the realistic sensor noise

# Focus
@export_group("Focus")
@export var focus_distance := 5.00
@export var autofocus_enabled := true
@export var manual_focus_distance := 1.00

# Lighting
@export_group("Key Light")

@export var key_distance := 1.5
@export var key_height := 1.9
@export var key_temperature := 5600.0
@export var key_intensity := 1.5 # with f/4, 180° at 24 fps, ISO 800: skin correctly exposed
@export var key_angle := 45.0
@export var key_tilt := 0
@export var key_pan := 0

@export_group("Fill Light")

@export var fill_distance := 1.5
@export var fill_height := 1.9
@export var fill_temperature := 5600.0
@export var fill_intensity := 0.75 # 1 stop under the key (a 2:1 lighting ratio)
@export var fill_angle := 135.0
@export var fill_tilt := 0
@export var fill_pan := 0

@export_group("Rim Light")

@export var rim_distance := 1.5
@export var rim_height := 2.3 # above the key, so it lights her hair and stays out of the lens
@export var rim_temperature := 5600.0
@export var rim_intensity := 2.0
@export var rim_angle := 225.0 # 45° behind her, on the side opposite the key
@export var rim_tilt := 0
@export var rim_pan := 0


# Shutter speeds the shutter slider steps through, as 1/denominator seconds.
# The 50 Hz (PAL) series used in Australia, not the 60 Hz NTSC one
# (15/30/60/125...): every multiple of 50 from 1/50 to 1/1000, wider steps
# above that, and 50 Hz-friendly slow speeds below 1/50.
const SHUTTER_DENOMINATORS := [
	1, 2, 5, 10, 25,
	50, 100, 150, 200, 250, 300, 350, 400, 450, 500,
	550, 600, 650, 700, 750, 800, 850, 900, 950, 1000,
	1500, 2000, 3000, 4000,
]


# Shutter angles the shutter angle slider steps through. A film camera's
# shutter is a spinning disc open for this much of each turn, one turn a frame,
# so the exposure time is (angle / 360) / frame rate: 180° at 24 fps is 1/48 s,
# the classic "normal" motion blur. Each step doubles the time (one stop), bar
# 270°.
const SHUTTER_ANGLES := [11.25, 22.5, 45.0, 90.0, 180.0, 270.0, 360.0]
const FRAME_RATE := 24.0


static func angle_to_seconds(angle: float) -> float:
	return angle / 360.0 / FRAME_RATE


static func shutter_angle_label(index: int) -> String:
	var a: float = SHUTTER_ANGLES[index]
	return (str(int(a)) if a == floorf(a) else str(a)) + "°"


# The exposure time as text, "1/48" for 1/48 s.
static func seconds_label(seconds: float) -> String:
	return "1/" + str(roundi(1.0 / seconds)) if seconds < 1.0 else String.num(seconds, 1) + "\""


# Index of the listed angle closest (in stops) to the stored shutter speed.
func get_shutter_angle_index() -> int:
	var angle := shutter_speed * FRAME_RATE * 360.0
	var best := 0
	for i in SHUTTER_ANGLES.size():
		if absf(log(SHUTTER_ANGLES[i] / angle)) < absf(log(SHUTTER_ANGLES[best] / angle)):
			best = i
	return best


# The shutter as the info box shows it: "1/125 s", or "180° (1/48 s)".
func get_shutter_text() -> String:
	if use_shutter_angle:
		return "%s (%s s)" % [shutter_angle_label(get_shutter_angle_index()), seconds_label(shutter_speed)]
	return shutter_label(get_shutter_index()) + " s"


static func shutter_label(index: int) -> String:
	var d: int = SHUTTER_DENOMINATORS[index]
	return "1\"" if d == 1 else "1/" + str(d)


# Index of the listed shutter speed closest to the stored one, so presets saved
# with slightly different float rounding still land on the right step.
func get_shutter_index() -> int:
	var best := 0
	for i in SHUTTER_DENOMINATORS.size():
		if absf(1.0 / SHUTTER_DENOMINATORS[i] - shutter_speed) < absf(1.0 / SHUTTER_DENOMINATORS[best] - shutter_speed):
			best = i
	return best


func get_crop_factor() -> float:
	if sensor_width == 23.6:
		return 1.5
	elif sensor_width == 17.3:
		return 2.0
	return 1.0


# The text in the overlay info box. Lives here because it is built purely from
# these settings, so every controller shows the same thing through
# main.update_info_label() instead of keeping its own copy.
func get_summary() -> String:
	return (
		"Camera: %s | %.0fmm\n" % [sensor_name, focal_length]
		+ "Exposure: f/%.1f | %s | ISO %d\n" % [aperture, get_shutter_text(), iso]
		+ "WB: %dK\n" % int(white_balance)
		+ "Focus: %.1fm" % focus_distance
	)
