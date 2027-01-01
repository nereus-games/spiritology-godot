@tool
## The add-on's texts, in the editor's language. The game's translations are not loaded in the
## editor, so the .po files are read here directly.
extends RefCounted

const LOCALES: Array[String] = ["en", "fr"]

static var _translation: Translation


## The game's language closest to the editor's.
static func locale() -> String:
	var wanted := TranslationServer.get_tool_locale().get_slice("_", 0)
	return wanted if LOCALES.has(wanted) else LOCALES[0]


static func t(key: String) -> String:
	if _translation == null:
		_translation = load("res://translations/%s.po" % locale())
	var text := String(_translation.get_message(key)) if _translation != null else ""
	return key if text == "" else text
