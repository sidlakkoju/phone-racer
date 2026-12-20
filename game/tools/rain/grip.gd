extends Node
## The layer of water at each tire feeds the sound mix in every mode.
## The native tire model also feels it in free drive. Races and hot laps
## keep the grip that the AI's braking points were tuned for.

# NativeCar.set_tuning reads a Resource by property name. Forward unmodified
# fields to the live setup, avoiding a new CarTuning resource every tick.
class ContactTuning extends Resource:
	var source: CarTuning
	var tire_grip: float
	var rear_grip_scale: float

	func _get(property: StringName) -> Variant:
		return source.get(property)


var drive: DriveScene
var enabled := OS.get_environment("RAIN_GRIP") != "dry"
var wheel_water := PackedFloat32Array([0, 0, 0, 0])
var _noise := Image.new()
var _wet := ContactTuning.new()
var _fans: CarActuators


func start(scene: DriveScene) -> void:
	drive = scene
	name = "WetGrip"
	# Use the same source as WET_ROAD, including when running headless.
	_noise.load_webp_from_buffer(FileAccess.get_file_as_bytes("res://env/surfaces/noise.webp"))
	# Filter out texture features smaller than a tire contact patch.
	_noise.resize(256, 256, Image.INTERPOLATE_TRILINEAR)
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_physics_priority = -1 # After drive inputs, just before Car steps.
	drive.add_child(self)


func _physics_process(_delta: float) -> void:
	var car := drive.car
	for i in 4:
		wheel_water[i] = _water(car.wheels[i])
	# The regular Rain preset already applies water at the contact patch.
	if not enabled or drive.track.wet or drive.place != "track" or drive.race.in_race():
		_restore()
		return

	# Start free drive without the track car's suction assist. Use the
	# normal actuator so its sound, skirts and downforce agree. Leave
	# explicit choices from the in-game controls alone.
	if _wet.source != car.tuning:
		_restore()
		_wet.source = car.tuning
		var controls := car.model().actuators if car.model() != null else null
		if car.definition.id == "roadster" and controls != null and controls.get_control("fans") == "auto":
			_fans = controls
			_fans.set_control("fans", "off")

	# Feed the native combined-slip tire model without touching car.tuning.
	var fast := smoothstep(12.0, 58.0, car.linear_velocity.length())
	var front := _axle(0, fast)
	var rear := _axle(2, fast)
	_wet.tire_grip = car.tuning.tire_grip * front
	_wet.rear_grip_scale = car.tuning.rear_grip_scale * rear / front
	car._core.set_tuning(_wet)


func _restore() -> void:
	if _wet.source == null:
		return
	if _fans != null and _fans.get_control("fans") == "off":
		_fans.set_control("fans", "auto")
	_fans = null
	_wet.source = null
	drive.car._core.set_tuning(drive.car.tuning)


func _axle(first: int, fast: float) -> float:
	# NativeCar exposes a front and a rear limit. Combine the two wheel
	# losses in proportion to their share of the axle's normal load.
	var load := 0.0
	var loss := 0.0
	for i in range(first, first + 2):
		var wheel := drive.car.wheels[i]
		if not wheel.grounded:
			continue
		load += wheel.load
		if wheel.surface_kind in [RaceTrack.Surface.ROAD, RaceTrack.Surface.CURB]:
			var water := wheel_water[i]
			# Even the drained racing line stays damp. Deeper pools impose
			# a further, bounded penalty at speed as the tread struggles to clear.
			loss += wheel.load * (0.10 + 0.14 * water + 0.12 * fast * water * water)
	return 1.0 - loss / maxf(load, 1.0)


func _water(wheel: Car.Wheel) -> float:
	if not wheel.grounded:
		return 0.0
	if wheel.surface_kind == RaceTrack.Surface.CURB:
		return 0.85
	var track := drive.track
	var i := wheel.track_hint
	if wheel.surface_kind != RaceTrack.Surface.ROAD or i < 0 or i >= track.points.size():
		return 0.0

	# Mirror the large-scale puddles and drained tire bands in road.gdshader.
	# Omit fine grooves, the normal map and the trail left *behind* the axle.
	var p := wheel.contact
	var world := Vector2(p.x, p.z)
	var pool := _sample(world * 0.016)
	var grain := _sample(world * 0.072)
	var depth := 0.43 * pool.r + 0.28 * pool.g + 0.21 * grain.g + 0.08 * grain.a
	var along := (p - track.points[i]).dot(track.tangents[i])
	var d := track.lateral_offset(p, i)
	var s := track.surfaces.s_at[i] + along
	var streaks := _sample(Vector2(s * 0.003, d * 0.082))
	var j := posmod(i + (1 if along >= 0.0 else -1), track.points.size())
	var line := drive.race.line.line_d
	var dl := d - lerpf(line[i], line[j], absf(along) / RaceTrack.SAMPLE_SPACING)
	var edge := (absf(dl) - 0.78) / 0.22
	depth += 0.14 * (streaks.a - 0.5) - 0.13 * exp(-0.5 * edge * edge) - 0.04 * exp(-0.5 * dl * dl / 5.76)
	return 0.6 * smoothstep(0.28, 0.57, depth) + 0.4 * smoothstep(0.47, 0.57, depth)


# Repeat and bilinearly filter like the asphalt shader, also at negative UVs.
func _sample(uv: Vector2) -> Color:
	var pixel := uv * Vector2(_noise.get_size()) - Vector2(0.5, 0.5)
	var base := Vector2i(pixel.floor())
	var t := pixel - pixel.floor()
	var x := posmod(base.x, _noise.get_width())
	var y := posmod(base.y, _noise.get_height())
	var x1 := (x + 1) % _noise.get_width()
	var y1 := (y + 1) % _noise.get_height()
	var a := _noise.get_pixel(x, y).lerp(_noise.get_pixel(x1, y), t.x)
	var b := _noise.get_pixel(x, y1).lerp(_noise.get_pixel(x1, y1), t.x)
	return a.lerp(b, t.y)
