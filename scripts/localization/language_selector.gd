extends VBoxContainer
## Named in both languages so the player can always find their way back.
const ComicTheme := preload("res://scripts/ui/comic_ui.gd")
const FontBold := preload("res://assets/fonts/Poppins-ExtraBold.ttf")
var choices: Array[Button] = []
var status: Label

func _ready() -> void:
	name = "LanguageSelector"
	add_theme_constant_override("separation", 6)
	var title := Label.new()
	title.text = "JAZYK / LANGUAGE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", FontBold)
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color("#284334"))
	add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	for code: String in ["cs", "en"]:
		var button := Button.new()
		button.name = "Czech" if code == "cs" else "English"
		button.text = "Čeština" if code == "cs" else "English"
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		button.custom_minimum_size = Vector2(0, 48)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font", FontBold)
		button.add_theme_font_size_override("font_size", 15)
		button.set_meta("language_code", code)
		button.pressed.connect(_choose.bind(code))
		row.add_child(button)
		choices.append(button)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color("#8f3029"))
	status.visible = false
	add_child(status)
	_refresh()

func _choose(code: String) -> void:
	var error := GameLocale.set_language(code)
	status.text = "Jazyk se nepodařilo uložit. Zkus to prosím znovu." if error != OK else ""
	status.visible = error != OK
	_refresh()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh()

func _refresh() -> void:
	for button in choices:
		var selected := str(button.get_meta("language_code")) == GameLocale.language
		button.disabled = selected
		ComicTheme.apply_button(button, ComicTheme.GREEN if selected else ComicTheme.CREAM, ComicTheme.INK, 12)
