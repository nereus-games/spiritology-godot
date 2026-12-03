## The development shortcuts (F1 to F4): one gate, so that none of them reaches a release export.
##
## Raw keys rather than actions in project.godot: these are tools, not game commands anyone
## should be remapping.
extends RefCounted

## Null follows the build. A check sets it to exercise the release behaviour, which a debug
## build could not show otherwise; it must put it back to null.
static var forced: Variant = null


static func enabled() -> bool:
	return OS.is_debug_build() if forced == null else bool(forced)


## A fresh press of `keycode`, and only while the shortcuts are enabled.
static func pressed(event: InputEvent, keycode: Key) -> bool:
	return (
		enabled()
		and event is InputEventKey
		and event.pressed
		and not event.echo
		and event.keycode == keycode
	)
