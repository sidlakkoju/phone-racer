class_name RaceSettings
extends Resource

@export var ai_level := 3.0
@export var opponents := 7.0
@export var laps := 3.0
@export var car := 0.0
@export var paint := 0.0
@export var roadster_rims := "stock"
@export var roadster_calipers := "red"
@export var lighting := 0.0
@export var graphics := 2.0
@export var native_resolution := false
@export var metal_rays := false
@export var frame_rate := 0.0
@export var track := "circuit"
@export var mode := "race"
@export var units := "mph"
@export_range(-10, 10) var steering_sensitivity := 0
## The web's motion blur (MotionBlur): 1 on, 0 off, -1 not chosen yet, which defaults
## to off on touch screens and for browsers asking for reduced motion.
@export var motion_blur := -1.0
