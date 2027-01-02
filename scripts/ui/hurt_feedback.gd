## The shake and flash of whoever has just lost DEN: a rival's artwork centre screen, a player
## character's cell in the turn order.
##
## Display only. Nothing waits for it, so it never delays a turn. It moves the part through its
## `offset_transform`, which no container lays out and the turn-order slide does not use, and it
## always ends at rest; a second hit replaces the first instead of adding to it.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

## How long it lasts, in seconds.
const DURATION := 0.5
## How many times it swings to each side, and how many times it flashes, over that time.
const SWINGS := 5
const FLASHES := 2
## The tint at the height of a flash: bright and red, to show on dark and white artwork alike.
const FLASH := Color(1.9, 0.45, 0.45)

const _TWEEN_META := &"hurt_tween"


## Plays it on `part`, `amplitude` pixels wide at first. `tint` is the colour property it flashes,
## one that nothing else writes to. `elapsed` is how far it has already run, for a part rebuilt
## half-way.
static func play(part: Control, tint: StringName, amplitude: float, elapsed := 0.0) -> void:
	if elapsed >= DURATION:
		return
	if is_playing(part):
		part.get_meta(_TWEEN_META).kill()
	part.offset_transform_enabled = true
	var tween := part.create_tween()
	part.set_meta(_TWEEN_META, tween)
	var step := func(progress: float) -> void: _pose(part, tint, amplitude, progress)
	tween.tween_method(step, elapsed / DURATION, 1.0, DURATION - elapsed)


static func is_playing(part: Control) -> bool:
	if not part.has_meta(_TWEEN_META):
		return false
	var tween: Tween = part.get_meta(_TWEEN_META)
	return tween.is_valid() and tween.is_running()


## The part as it stands `progress` of the way through, from 0 to 1, where it is at rest.
static func _pose(part: Control, tint: StringName, amplitude: float, progress: float) -> void:
	var left := 1.0 - progress
	part.offset_transform_position.x = sin(progress * SWINGS * TAU) * amplitude * left
	part.set(tint, Color.WHITE.lerp(FLASH, absf(sin(progress * FLASHES * PI)) * left))
