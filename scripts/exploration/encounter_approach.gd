## What the player sees between contact with a rival group and the encounter screen: the view
## snaps round to the tile the group comes from, the group rushes onto the duo's tile, and its
## silhouette, turning black as it nears, floods the screen. The encounter opens beneath.
##
## It is how the player reads what has just happened — who came, and from where — so it plays on
## every contact, whoever made it (Néd, 2027-01-01). It is DRAWN only: in the model the group never
## leaves its tile, which is where the encounter's aftermath (rest, flight) expects it, and where
## [method play] puts it back once the screen is black.
##
## Two characters that already share a tile (a fall off a plank, the top of a staircase, a
## teleport) have nowhere to come from: the screen goes black, and that is all.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

## How long the rush takes, in seconds, whatever the distance: one tile, or two and a floor on a
## staircase. PLACEHOLDER: the prototype's own figure is not at hand. The view turns at
## [member PlayerController.yaw_follow_speed], which is the prototype's.
const RUSH_TIME := 0.45
## How long the black takes when there is no rush to see.
const BLACKOUT_TIME := 0.2
## The rush gathers speed (an exponent: 1 is a steady pace).
const RUSH_EASE := 1.8
## How far from the camera the sprite stops, in metres: near enough to overflow the screen, and
## clear of the camera's near plane.
const STOP_SHORT := 0.2
## From how far into the rush, 0 to 1, the silhouette darkens, and the screen with it.
const DARKEN_FROM := 0.35
const FLOOD_FROM := 0.7
## Farther than this, in metres on the ground, is no contact, and there is no rush to draw: a group
## taken on from a watch (`scouting.gd`), or one a trap has just carried off.
const MAX_REACH := 2.5


## Plays the approach of `rival` and returns once the screen is black. The caller holds the
## player's input meanwhile, and lifts the black ([method TransitionManager.lift_flood]).
static func play(player: Node3D, rival: Node3D) -> void:
	# A group falling onto the duo is seen to land first. Timed on the player: see the tween below.
	var falling: float = rival.fall_time_left()
	if falling > 0.0:
		var landing := player.create_tween()
		landing.tween_interval(falling)
		await landing.finished
		if not is_instance_valid(rival):
			return
	rival.finish_move()
	if not is_instance_valid(rival) or rival.is_queued_for_deletion():
		return
	var home := rival.global_position
	var gap := home - player.global_position
	var reach := Vector2(gap.x, gap.z).length()
	var rushes := reach > STOP_SHORT and reach <= MAX_REACH
	var pitch := 0.0
	if rushes:
		# A group on the same floor is looked at level; one up or down the stairs, in the face.
		pitch = rad_to_deg(atan2(gap.y, reach))
		await player.snap_view_to(rival.tile, pitch)
		if not is_instance_valid(rival):
			return
	var end := player.global_position + Vector3(gap.x, 0.0, gap.z).normalized() * STOP_SHORT
	var sprite := rival.get_node_or_null("Sprite3D") as Sprite3D
	var colour := sprite.modulate if sprite != null else Color.WHITE
	var was_visible := rival.visible
	rival.visible = true  # it may come out of the dark
	# Bound to the player, who outlives the group: a tween dies with its node, and this would wait
	# for it for ever.
	var tween := player.create_tween()
	if rushes:
		var step := func(t: float) -> void:
			TransitionManager.flood(inverse_lerp(FLOOD_FROM, 1.0, t))
			player.get_node("CameraRig").set_pitch(lerpf(pitch, 0.0, t))
			if not is_instance_valid(rival):
				return
			rival.global_position = home.lerp(end, pow(t, RUSH_EASE))
			if sprite != null:
				var dark := clampf(inverse_lerp(DARKEN_FROM, 1.0, t), 0.0, 1.0)
				sprite.modulate = colour.lerp(Color(0.0, 0.0, 0.0, colour.a), dark)
		tween.tween_method(step, 0.0, 1.0, RUSH_TIME)
	else:
		tween.tween_method(TransitionManager.flood, 0.0, 1.0, BLACKOUT_TIME)
	await tween.finished
	if not is_instance_valid(rival):
		return
	rival.global_position = home
	rival.visible = was_visible
	if sprite != null:
		sprite.modulate = colour
