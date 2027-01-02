## Serene Waves (spodra).
##
## The ENCOUNTER half, handled here — "talking to your teammate will revitalise them and remove
## their weakness for the ongoing turn" — gives the teammate Y DEN back and strips its weakness
## for the current turn.
##
## The EXPLORATION halves live on the dungeon side, read with [method GameSession.party_has_talent]:
##  - "when entering a dungeon, reveals the initial position of individuals in the entry / ground
##    level" is asked by `exploration.gd` and kept by `dungeon_sight.gd`, for the map to draw;
##  - "Meditating in a dungeon reveals traps at X tiles or less" is in
##    `exploration_extra_actions.gd`, through the dungeon's reveal phase.
##
## Talk targets only RIVALS by default; this talent extends it to the TEAMMATE through
## [method allows_ally_talk] — the menu then adds the allies to Talk's targets, see
## EncounterManager.talk_targets — and [method on_talk_resolved] applies the healing.
extends "res://scripts/encounter/talents/talent_script.gd"

## PLACEHOLDER: the design doc writes "Y DEN" without a number. For scale, max_den = 100.
const TEAMMATE_DEN := 20


func allows_ally_talk(_manager) -> bool:
	return true


func on_talk_resolved(manager, speaker, target, _effective: bool) -> void:
	if speaker != owner or target == null:
		return
	# Only when talking to a TEAMMATE: same side, and not oneself.
	if target.is_player != owner.is_player or target == owner:
		return
	var before: int = target.den
	target.recover_den(TEAMMATE_DEN)
	# Help like any other: Moral Elevation, on the other side, looks for it in the history.
	manager.history.record_aid(owner, target, manager.history.AidKind.DEN, target.den - before)
	target.override_weakness(GameEnums.Energy.NONE, owner, target.THIS_TURN)
	manager.note_talent(
		_tr("LOG_TALENT_SERENE_WAVES") % [_label(), target.display_name(), TEAMMATE_DEN]
	)


func _label() -> String:
	return String(TranslationServer.translate(talent.name_key())) if talent else "Serene Waves"
