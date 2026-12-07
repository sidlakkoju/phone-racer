class_name EngineSound
extends Resource

@export var car_id := ""
@export var cylinders := 8.0
@export var flat := 0.0
@export var engine_burble := 1.0
@export var exhaust_tone := 1.0
@export var engine_rasp := 0.5
@export var intake_roar := 0.6
@export var overrun_crackle := 0.5
@export var scream := 0.0
# Electric drivetrains: no cylinders and no idle. motor_whine is the tones of
# the motor and its reduction gears, gear_rush the mechanical noise under them,
# inverter_sing the high note off the line, and fan_hum the ground-effect fans
# (if the car has them), which run from a standstill.
@export var electric := 0.0
@export var motor_whine := 1.0
@export var gear_rush := 1.0
@export var inverter_sing := 0.5
@export var fan_hum := 0.0
