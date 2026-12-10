extends Node

func _enter_tree() -> void:
	GameLocale.initialize()

func _exit_tree() -> void:
	# Remove the scripted Translation before the scripting runtime shuts down.
	# TranslationServer otherwise retains it beyond autoload destruction.
	if GameLocale.translation != null:
		TranslationServer.remove_translation(GameLocale.translation)
		GameLocale.translation = null
