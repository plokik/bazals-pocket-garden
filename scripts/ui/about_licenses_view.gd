extends Control
## Read-only, offline notices. It stays inside Settings' existing modal guard.
signal closed

const SageSkin := preload("res://scripts/ui/sage_game_skin.gd")
const FontSemiBold := preload("res://assets/fonts/Poppins-SemiBold.ttf")
const Bold := preload("res://assets/fonts/Poppins-ExtraBold.ttf")
const CATALOG := "res://assets/licenses/third_party_notices.json"
const CATEGORY_TITLES := {
	"engine": "Herní engine", "fonts": "Písma", "android": "Knihovny Androidu",
	"native": "Nativní knihovny", "shared": "Společné licenční texty",
}

var sections: Array[Dictionary] = []
var page := "home"
var category := ""
var section_id := ""
var title: Label
var introduction: Label
var search: LineEdit
var list_scroll: ScrollContainer
var entries: VBoxContainer
var document: RichTextLabel
var back: Button
var card: PanelContainer
var entry_buttons: Array[Button] = []


func _ready() -> void:
	name = "AboutLicenses"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	set_meta("component", "offline_about_licenses_v1")
	card = PanelContainer.new()
	add_child(card)
	card.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	card.anchor_left = 0.055
	card.anchor_right = 0.945
	card.anchor_top = 0.04
	card.anchor_bottom = 0.96
	card.add_theme_stylebox_override("panel", SageSkin.box("cream", 16))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)
	title = _label("O HŘE A LICENCE", 20, true)
	title.custom_minimum_size.y = 52
	column.add_child(title)
	introduction = _label("", 13)
	column.add_child(introduction)
	search = LineEdit.new()
	search.name = "LicenseSearch"
	search.placeholder_text = "Najít knihovnu nebo licenci"
	search.custom_minimum_size.y = 50
	search.add_theme_font_override("font", FontSemiBold)
	search.add_theme_font_size_override("font_size", 13)
	search.add_theme_color_override("font_color", SageSkin.INK)
	search.add_theme_color_override("font_placeholder_color", SageSkin.MUTED)
	search.add_theme_stylebox_override("normal", SageSkin.box("cream", 10))
	search.add_theme_stylebox_override("focus", SageSkin.box("sage", 10))
	search.text_changed.connect(func(_query: String) -> void: _populate_category())
	column.add_child(search)
	list_scroll = ScrollContainer.new()
	list_scroll.name = "LicenseListScroll"
	list_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.follow_focus = true
	list_scroll.scroll_deadzone = 12
	column.add_child(list_scroll)
	entries = VBoxContainer.new()
	entries.size_flags_horizontal = SIZE_EXPAND_FILL
	entries.add_theme_constant_override("separation", 10)
	list_scroll.add_child(entries)
	document = RichTextLabel.new()
	document.name = "OriginalLicenseText"
	document.size_flags_vertical = SIZE_EXPAND_FILL
	document.bbcode_enabled = false
	document.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	document.selection_enabled = true
	document.context_menu_enabled = true
	document.scroll_following = false
	document.add_theme_font_override("normal_font", FontSemiBold)
	document.add_theme_font_size_override("normal_font_size", 14)
	document.add_theme_color_override("default_color", SageSkin.INK)
	document.add_theme_constant_override("line_separation", 4)
	column.add_child(document)
	back = _button("ZPĚT", navigate_back)
	back.name = "LicenseBack"
	column.add_child(back)
	_load_catalog()
	show_home()


func _load_catalog() -> void:
	sections.clear()
	if not FileAccess.file_exists(CATALOG): return
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not raw is Dictionary or raw.get("schema_version") != 1: return
	for item: Variant in raw.get("sections", []):
		if item is Dictionary and str(item.get("status", "")) == "documented":
			sections.append(item)


func show_home() -> void:
	page = "home"
	category = ""
	section_id = ""
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_INHERIT
	title.text = "O HŘE A LICENCE"
	introduction.text = "Bazal’s Pocket Garden\n" + GameLocale.text("Verze %s") % ProjectSettings.get_setting("application/config/version", "")
	introduction.show()
	search.hide()
	document.hide()
	list_scroll.show()
	_clear_entries()
	for key: String in CATEGORY_TITLES:
		if sections.any(func(item: Dictionary) -> bool: return str(item.get("category", "")) == key):
			_add_entry(str(CATEGORY_TITLES[key]), show_category.bind(key), "category_" + key)
	if entry_buttons.is_empty(): entries.add_child(_label("Licenční texty se nepodařilo načíst.", 14))
	entries.add_child(_label("Licence jsou uvedené v původním znění a dostupné bez internetu.", 12))
	list_scroll.scroll_vertical = 0


func show_category(wanted: String) -> void:
	category = wanted
	page = "category"
	section_id = ""
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_INHERIT
	title.text = str(CATEGORY_TITLES.get(category, "O HŘE A LICENCE"))
	introduction.hide()
	document.hide()
	list_scroll.show()
	search.show()
	search.text = ""
	_populate_category()


func _populate_category() -> void:
	if page != "category": return
	_clear_entries()
	var query := search.text.strip_edges().to_lower()
	for item: Dictionary in sections:
		if str(item.get("category", "")) != category: continue
		var label := str(item.get("title", ""))
		if not query.is_empty() and not query in (label + " " + str(item.get("id", ""))).to_lower(): continue
		_add_entry(label, show_notice.bind(str(item.id)), str(item.id), false)
	if entry_buttons.is_empty(): entries.add_child(_label("Nic nenalezeno.", 14))
	list_scroll.scroll_vertical = 0


func show_notice(wanted: String) -> void:
	for item: Dictionary in sections:
		if str(item.get("id", "")) != wanted: continue
		page = "document"
		section_id = wanted
		# Library names and legal text must not pass through machine translation.
		title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		title.text = str(item.title)
		introduction.hide()
		search.release_focus()
		search.hide()
		list_scroll.hide()
		document.show()
		document.text = notice_text(item)
		document.scroll_to_line(0)
		return


static func notice_text(item: Dictionary) -> String:
	var text := str(item.get("body", ""))
	var path := str(item.get("text_path", ""))
	if path.begins_with("res://assets/licenses/") or path == "res://assets/fonts/OFL-Poppins.txt":
		if FileAccess.file_exists(path):
			text += "\n\n" + FileAccess.get_file_as_string(path)
	return text


func navigate_back() -> void:
	if page == "document":
		page = "category"
		section_id = ""
		title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_INHERIT
		title.text = str(CATEGORY_TITLES.get(category, "O HŘE A LICENCE"))
		document.hide()
		search.show()
		list_scroll.show()
	elif page == "category":
		search.release_focus()
		show_home()
	else:
		closed.emit()


func _clear_entries() -> void:
	entry_buttons.clear()
	for child in entries.get_children():
		entries.remove_child(child)
		child.queue_free()


func _add_entry(caption: String, callback: Callable, id: String, translate := true) -> void:
	var button := _button(caption, callback)
	button.set_meta("license_entry", id)
	if not translate: button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	entries.add_child(button)
	entry_buttons.append(button)


func _button(caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.y = 56
	button.set_meta("touch_target_min_height", 56)
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.add_theme_font_override("font", Bold)
	button.add_theme_font_size_override("font_size", 13)
	for state in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, SageSkin.box("sage", 10))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, SageSkin.INK)
	button.pressed.connect(callback)
	return button


func _label(caption: String, font_size: int, bold := false) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", Bold if bold else FontSemiBold)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", SageSkin.INK)
	return label
