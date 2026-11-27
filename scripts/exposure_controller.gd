extends Node

@onready var main = get_tree().root.find_child("Main", true, false)

var settings:
	get:
		return main.settings

@onready var world_env = %WorldEnvironment
@onready var camera = %"POV Cam"

@onready var aperture_slider = %ApertureSlider
@onready var aperture_num = %ApertureNum

@onready var ISO_slider = %ISOSlider
@onready var ISO_num = %ISONum

@onready var shutter_slider = %ShutterSlider
@onready var shutter_num = %ShutterNum

@onready var shutter_mode_toggle = %ShutterAngleSpeedToggle # on = speed
@onready var shutter_speed_group = %ShutterSpeedGroup
@onready var shutter_angle_group = %"ShutterAngle Group"
@onready var shutter_angle_title = %"Shutter Angle"
@onready var shutter_angle_slider = %ShutterAngleSlider
@onready var shutter_angle_num = %ShutterAngleNum

# The exposure (EV at ISO 100) the scene is calibrated to: what the default key
# light gives at her face, and what the default camera settings make, f/4 at
# 1/48 s and ISO 800: log2(4² × 48) − log2(800 / 100) = log2(96) ≈ 6.58.
const SCENE_EV := 6.584963
var shutter_index := 7
var shutter_angle_index := 4

var _last_brightness = null

func get_camera_ev() -> float:
	return log((settings.aperture * settings.aperture) / settings.shutter_speed) / log(2.0)

func get_final_ev() -> float:
	var camera_ev = get_camera_ev()
	var ISO_adjustment = log(settings.iso / 100.0) / log(2.0)

	return camera_ev - ISO_adjustment

func get_exposure_difference() -> float:
	return get_final_ev() - SCENE_EV

# What an incident light meter held at the subject's face, its white dome
# pointed at the camera, would recommend: it adds up the light reaching the
# face from each light that's on (intensity / distance², the falloff Godot's
# lights use) and reads SCENE_EV for the default rig, the exposure the scene is
# calibrated to. So dimming or moving a light changes the reading, the way it
# does in a real studio.
# The dome takes in a light by how much of the dome the light sees, (1 + cos θ)
# / 2 for a light at angle θ from the camera: all of a light beside the camera,
# half of one beside the subject, and little of a rim light behind her, which
# lights her edges, not the face the camera sees. So a rim light only nudges
# the reading (about 1/3 stop for the default one), as with a real meter.
# (The fixed room fill and ambient light are left out, as a meter in the
# subject's position would mostly see the studio lights.)
const DEFAULT_KEY_ILLUMINANCE := 0.6457 # 1.5 / (1.5² + (1.9 - 1.63)²): the default key at the default face height
# How much of the default key the dome takes in: it is 46° off the camera
# axis, so (1 + cos 46°) / 2. Dividing by it keeps the default rig reading
# SCENE_EV.
const DEFAULT_KEY_DOME_RESPONSE := 0.847

# The lights' intensity sliders in real units: lux measured 1 m in front of
# the light, the way LED panels are rated. An incident meter (calibration
# constant 250, ISO 100) reads SCENE_EV at 2.5 × 2^SCENE_EV = 240 lux, which is
# what the default key gives at the face (DEFAULT_KEY_ILLUMINANCE), so one unit
# of light_energy is 240 / 0.6457 ≈ 372 lux at 1 m. The default key (1.5) is
# about 560 lux at 1 m and 240 lux on her face, a small LED panel turned well
# down: the light level of a film set at ISO 800.
const LUX_AT_1M_PER_ENERGY := 2.5 * 96.0 / DEFAULT_KEY_ILLUMINANCE

static func lux_at_1m_text(energy: float) -> String:
	var lux := energy * LUX_AT_1M_PER_ENERGY
	if lux < 1000.0:
		return "%d lx" % roundi(lux)
	if lux < 100000.0:
		return "%.1fk lx" % (lux / 1000.0)
	return "%dk lx" % roundi(lux / 1000.0)

func get_incident_ev() -> float:
	var face: Vector3 = main.head_target.global_position
	var to_camera: Vector3 = (main.camera.global_position - face).normalized()
	var illuminance := 0.0
	for light in [main.key_light, main.fill_light, main.rim_light]:
		if light.visible:
			var to_light: Vector3 = light.global_position - face
			var dome_response := (1.0 + to_camera.dot(to_light.normalized())) * 0.5
			illuminance += dome_response * light.light_energy / maxf(to_light.length_squared(), 0.01)
	return SCENE_EV + log(maxf(illuminance, 1e-4) / (DEFAULT_KEY_ILLUMINANCE * DEFAULT_KEY_DOME_RESPONSE)) / log(2.0)

# The meter reading as shown: how far the camera's exposure is from what the
# meter recommends, in stops. + is brighter (over), - is darker (under).
# Rounded to 1/3 stop, the steps a camera's meter scale shows.
func get_meter_text() -> String:
	var stops = round((get_incident_ev() - get_final_ev()) * 3.0) / 3.0
	if stops == 0.0:
		return "0.0 EV (correct)"
	return "%+.1f EV (%s)" % [stops, "over" if stops > 0.0 else "under"]

# Sensor noise is the engine's (CameraAttributes grain, type Digital): a
# sensor holding 1400 electrons per square micrometre at base ISO (50,000 in a
# 24MP full-frame pixel), with shot and read noise, and the ISO as its gain.
# The camera's attributes know the sensor size (main.set_lens), so at the same
# pixel count a smaller sensor's pixels collect less light and its noise grows
# with the crop factor: APS-C is about 1.2 stops and MFT 2 stops noisier than
# full frame for the same exposure.
# baseline_noise_multiplier (in the default settings) tunes how strong it looks.

# "Exaggerate noise" scales the realistic noise up by this much, for showing it
# on a projector or a small window, where real full-frame noise is subtle.
const NOISE_EXAGGERATION := 8.0

@onready var exaggerate_noise_toggle = %ExaggerateNoise

func update_noise():
	camera.attributes.exposure_sensitivity = settings.iso
	camera.attributes.grain_intensity = settings.baseline_noise_multiplier * (NOISE_EXAGGERATION if settings.exaggerate_noise else 1.0)

func _on_exaggerate_noise_toggled(toggled_on: bool) -> void:
	settings.exaggerate_noise = toggled_on
	update_noise()

# Puts the sliders, grain and brightness back in line with main.settings.
# Called by main.apply_settings() at startup and after a preset load/reset.
func sync_from_settings():
	shutter_index = settings.get_shutter_index()
	shutter_slider.max_value = CinemaSettings.SHUTTER_DENOMINATORS.size() - 1
	aperture_slider.set_value_no_signal(settings.aperture)
	ISO_slider.set_value_no_signal(settings.iso)
	shutter_slider.set_value_no_signal(shutter_index)
	# Presets saved before the shutter angle existed load in angle mode (the
	# default now) with any speed: one that is no angle step at 24 fps, say
	# 1/250, stays in Shutter Speed mode so it loads exactly as it was saved.
	shutter_angle_index = settings.get_shutter_angle_index()
	var angle_seconds := CinemaSettings.angle_to_seconds(CinemaSettings.SHUTTER_ANGLES[shutter_angle_index])
	if settings.use_shutter_angle and absf(angle_seconds / settings.shutter_speed - 1.0) > 0.01:
		settings.use_shutter_angle = false
	shutter_angle_slider.set_value_no_signal(shutter_angle_index)
	shutter_mode_toggle.set_pressed_no_signal(not settings.use_shutter_angle)
	_show_shutter_mode()
	exaggerate_noise_toggle.set_pressed_no_signal(settings.exaggerate_noise)
	update_noise()
	update_exposure_display()


# aperture/shutter/iso only ever change via slider signals below, never per
# frame -- computing this in _process() every frame (as it used to be) redid
# the same log()/pow() math and rebuilt three label strings ~60x/sec for
# values that were almost always unchanged. Called once from
# sync_from_settings() and once from each relevant slider callback instead.
func update_exposure_display():
	var diff = get_exposure_difference()
	var brightness = pow(2.0, -diff)

	# adjustment_brightness lives on the Environment resource, so writing it
	# pushes a RenderingServer update across the JS/WASM bridge on web;
	# skip the call when exposure hasn't actually changed.
	if _last_brightness == null or absf(brightness - _last_brightness) > 0.0005:
		world_env.environment.adjustment_enabled = true
		world_env.environment.adjustment_brightness = brightness
		_last_brightness = brightness

	ISO_num.text = "ISO " + str(int(settings.iso))

	shutter_num.text = CinemaSettings.shutter_label(shutter_index)
	shutter_angle_num.text = CinemaSettings.shutter_angle_label(shutter_angle_index)
	shutter_angle_title.text = "Shutter Angle (%s s at %d fps)" % [CinemaSettings.seconds_label(CinemaSettings.angle_to_seconds(CinemaSettings.SHUTTER_ANGLES[shutter_angle_index])), CinemaSettings.FRAME_RATE]

	aperture_num.text = "f/" + str(snapped(settings.aperture, 0.1))

func _on_aperture_slider_value_changed(value):
	settings.aperture = value
	update_exposure_display()
	main.update_info_label()

func _on_iso_slider_value_changed(value):
	settings.iso = value
	update_noise()
	update_exposure_display()
	main.update_info_label()

func _on_shutter_slider_value_changed(value: float) -> void:
	shutter_index = int(value)
	settings.shutter_speed = 1.0 / CinemaSettings.SHUTTER_DENOMINATORS[shutter_index]
	update_exposure_display()
	main.update_info_label()


func _on_shutter_angle_slider_value_changed(value: float) -> void:
	shutter_angle_index = int(value)
	settings.shutter_speed = CinemaSettings.angle_to_seconds(CinemaSettings.SHUTTER_ANGLES[shutter_angle_index])
	update_exposure_display()
	main.update_info_label()


# The Shutter Angle / Shutter Speed switch. The exposure time moves to the
# nearest step of the slider being switched to, so what the slider shows is
# what the camera uses (1/125 s becomes 90°, 1/96 s, at 24 fps).
func set_shutter_mode(use_angle: bool) -> void:
	settings.use_shutter_angle = use_angle
	if use_angle:
		_on_shutter_angle_slider_value_changed(settings.get_shutter_angle_index())
		shutter_angle_slider.set_value_no_signal(shutter_angle_index)
	else:
		_on_shutter_slider_value_changed(settings.get_shutter_index())
		shutter_slider.set_value_no_signal(shutter_index)
	_show_shutter_mode()


func _show_shutter_mode() -> void:
	shutter_speed_group.visible = not settings.use_shutter_angle
	shutter_angle_group.visible = settings.use_shutter_angle
