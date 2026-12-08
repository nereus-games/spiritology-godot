## Thermal Beam — razél · Heat · normal · normal (10) · [damage]
## MECHANIC: the user picks 3 rival targets, repeats allowed, which take damage, reduced when the
## user is low: small between 50 and 75% DEN, mini below 50%.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func target_count() -> int:
	return 3


func execute(ctx: EncounterContext) -> void:
	var ratio := float(ctx.user.den) / maxf(ctx.user.max_den, 1)
	var tier := &"normal"
	if ratio < 0.5:
		tier = &"mini"
	elif ratio < 0.75:
		tier = &"small"
	# The user's three picks, topped up at random when it made fewer (an automatic agent names
	# one). A pick already dissolved by an earlier hit is skipped, not moved elsewhere.
	var picks: Array = ctx.targets.filter(func(t): return ctx.is_opponent(t))
	picks = picks.slice(0, target_count())
	while picks.size() < target_count():
		var extra = ctx.random_opponent()
		if extra == null:
			break
		picks.append(extra)
	for t in picks:
		if not t.is_dissolved():
			ctx.deal_damage(t, ctx.dmg(tier))
