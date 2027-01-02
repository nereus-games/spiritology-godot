## A small crossed-out eye, over a value of a player character that the rivals cannot see.
##
## Drawn rather than loaded: there is no art for it yet.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends Control

const SIDE := 15.0
const COLOR_BACK := Color(0.05, 0.05, 0.07)
const COLOR_EYE := Color(0.95, 0.95, 0.95)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(SIDE, SIDE)


func _draw() -> void:
	var middle := Vector2(SIDE, SIDE) * 0.5
	draw_circle(middle, SIDE * 0.5, COLOR_BACK, true, -1.0, true)
	# The two lids: arcs of a wide circle that meet at the corners of the eye.
	var wide := SIDE * 0.42
	var lift := SIDE * 0.22
	var half := asin(SIDE * 0.34 / wide)
	for lid in 2:
		var side := 1.0 - 2.0 * lid
		var turn := PI * 0.5 * -side
		draw_arc(
			middle + Vector2(0, lift * side),
			wide,
			turn - half,
			turn + half,
			10,
			COLOR_EYE,
			1.0,
			true
		)
	draw_circle(middle, SIDE * 0.1, COLOR_EYE, true, -1.0, true)
	var slash := Vector2(SIDE, -SIDE) * 0.3
	draw_line(middle - slash, middle + slash, COLOR_BACK, 3.0, true)
	draw_line(middle - slash, middle + slash, COLOR_EYE, 1.2, true)
