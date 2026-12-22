## One moment of a dialogue handed to the screen: a line to read, answers to pick from, or a trial.
## What [member EncounterManager.dialogue_runner] is given; it returns the rank of the option
## picked, or 1 / 0 for a trial passed or failed.
##
## It carries no tone: nothing that reads it could tell the player how an answer will be taken.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

enum Kind { SAY, CHOOSE, TRIAL }

var kind := Kind.SAY
var format := GameEnums.DialogueFormat.SMALL_TALK
## The rival speaking, and the player character it speaks with, who answers.
var rival
var character
## What the rival says, already translated.
var text := ""
## A line under the options, or "": what an open rival lets on about what it would like.
var hint := ""
var options: PackedStringArray = []
## The trial's rules (`qte.gd`).
var qte = null
