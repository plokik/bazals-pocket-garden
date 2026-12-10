class_name PlayerSettingsModalView
extends RefCounted
## Constructs the existing settings UI without owning preferences or save state.
## Main supplies the actions, including its guarded backup button factory.

const ComicUITheme := preload("res://scripts/ui/comic_ui.gd")
const PaintedModalShell := preload("res://scripts/ui/painted_modal_shell.gd")
const FontSemiBold := preload("res://assets/fonts/Poppins-SemiBold.ttf")
const FontExtraBold := preload("res://assets/fonts/Poppins-ExtraBold.ttf")
const AboutLicensesView := preload("res://scripts/ui/about_licenses_view.gd")

var root: Control
var settings_music_button: Button
var settings_sfx_button: Button
var settings_haptics_button: Button
var settings_motion_button: Button
var settings_music_slider: HSlider
var settings_sfx_slider: HSlider
var settings_status_label: Label
var _card: PanelContainer
var _column: VBoxContainer
var _close_button: Button
var _compact_column: VBoxContainer
var _content_scroll: ScrollContainer
var _compact_layout := false
var _layout_queued := false
var about_view: Control
var _intro: Label


func _init(
	action_button_factory: Callable,
	music_toggled: Callable,
	sfx_toggled: Callable,
	haptics_toggled: Callable,
	motion_toggled: Callable,
	music_volume_changed: Callable,
	sfx_volume_changed: Callable,
	show_backup: Callable,
	close_settings: Callable
) -> void:
	var modal := PaintedModalShell.create_overlay("fullscreen_player_settings_v1", 190, Color("#071823", 0.88), "PlayerSettingsModal")
	var overlay: Control = modal.overlay
	root = overlay
	# Main keeps the Control, rather than this construction helper. The root
	# therefore owns its resize controller for the lifetime of the modal.
	root.set_meta("settings_layout_controller", self)
	var card := PaintedModalShell.create_anchored_card(
		overlay,
		Rect2(0.055, 0.145, 0.89, 0.69),
		ComicUITheme.style_box(Color("#fff8df"), ComicUITheme.PURPLE, 5, 23, Color("#050d16", 0.58), 9, 16.0),
		"comic_audio_settings_card_v1"
	)
	var column := PaintedModalShell.create_column(card, 10)
	_card = card
	_column = column
	var banner := PanelContainer.new()
	banner.custom_minimum_size.y = 78
	banner.add_theme_stylebox_override("panel", ComicUITheme.style_box(ComicUITheme.PURPLE, ComicUITheme.GOLD, 4, 17, Color("#08131e", 0.35), 4, 8.0))
	var title := Label.new()
	title.text = "NASTAVENÍ HRÁČE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", FontExtraBold)
	title.add_theme_font_size_override("font_size", 25)
	title.add_theme_color_override("font_color", ComicUITheme.CREAM)
	title.add_theme_color_override("font_outline_color", ComicUITheme.INK)
	title.add_theme_constant_override("outline_size", 2)
	banner.add_child(title)
	column.add_child(banner)

	var intro := Label.new()
	_intro = intro
	intro.text = "Nastav atmosféru zahrady, herní efekty a jemnou mobilní odezvu. Vše se ukládá automaticky."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro.add_theme_font_override("font", FontSemiBold)
	intro.add_theme_font_size_override("font_size", 13)
	intro.add_theme_color_override("font_color", ComicUITheme.NAVY)
	column.add_child(intro)
	column.add_child(preload("res://scripts/localization/language_selector.gd").new())

	settings_music_button = _settings_toggle_button("HUDBA", music_toggled)
	settings_sfx_button = _settings_toggle_button("HERNÍ ZVUKY", sfx_toggled)
	settings_haptics_button = _settings_toggle_button("VIBRACE", haptics_toggled)
	settings_motion_button = _settings_toggle_button("ANIMACE", motion_toggled)
	var toggle_grid := GridContainer.new()
	toggle_grid.columns = 2
	toggle_grid.add_theme_constant_override("h_separation", 8)
	toggle_grid.add_theme_constant_override("v_separation", 8)
	for button in [settings_music_button, settings_sfx_button, settings_haptics_button, settings_motion_button]:
		toggle_grid.add_child(button)
	column.add_child(toggle_grid)

	column.add_child(_settings_slider_title("HLASITOST HUDBY"))
	settings_music_slider = _settings_slider(music_volume_changed)
	column.add_child(settings_music_slider)
	column.add_child(_settings_slider_title("HLASITOST EFEKTŮ"))
	settings_sfx_slider = _settings_slider(sfx_volume_changed)
	column.add_child(settings_sfx_slider)

	settings_status_label = Label.new()
	settings_status_label.text = "Teplá zahradní hudba · čitelné akční zvuky · jemné vibrace"
	settings_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settings_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_status_label.add_theme_font_override("font", FontSemiBold)
	settings_status_label.add_theme_font_size_override("font_size", 12)
	settings_status_label.add_theme_color_override("font_color", ComicUITheme.INK)
	column.add_child(settings_status_label)
	var backup_button: Button = action_button_factory.call("ZÁLOHA POSTUPU", show_backup)
	backup_button.custom_minimum_size.y = 60
	backup_button.add_theme_font_override("font", FontExtraBold)
	backup_button.add_theme_font_size_override("font_size", 16)
	ComicUITheme.apply_button(backup_button, ComicUITheme.BLUE, ComicUITheme.CREAM, 14)
	backup_button.set_meta("touch_target_min_height", 60)
	backup_button.set_meta("component", "phase47_local_backup_launcher_v1")
	column.add_child(backup_button)
	column.add_child(preload("res://scripts/ui/ad_privacy_options_view.gd").new())
	var about_button: Button = action_button_factory.call("O HŘE A LICENCE", _open_about)
	about_button.custom_minimum_size.y = 56
	about_button.add_theme_font_override("font", FontExtraBold)
	about_button.add_theme_font_size_override("font_size", 14)
	ComicUITheme.apply_button(about_button, ComicUITheme.GREEN, ComicUITheme.CREAM, 14)
	about_button.set_meta("component", "offline_licenses_launcher_v1")
	about_button.set_meta("touch_target_min_height", 56)
	column.add_child(about_button)

	var close_button := Button.new()
	close_button.text = "HOTOVO"
	close_button.set_meta("component", "sage_settings_done_action_v1")
	close_button.custom_minimum_size.y = 68
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.add_theme_font_override("font", FontExtraBold)
	close_button.add_theme_font_size_override("font_size", 18)
	ComicUITheme.apply_button(close_button, ComicUITheme.GREEN, ComicUITheme.CREAM, 15)
	close_button.set_meta("touch_target_min_height", 68)
	close_button.pressed.connect(close_settings)
	column.add_child(close_button)
	_close_button = close_button
	# The original column stays untouched when it fits. Compact screens get a
	# scrollable body and the same, always reachable 68px close action.
	_compact_column = PaintedModalShell.create_column(card, 10)
	_compact_column.visible = false
	_content_scroll = ScrollContainer.new()
	_content_scroll.name = "SettingsContentScroll"
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll.follow_focus = true
	_content_scroll.scroll_deadzone = 12
	_compact_column.add_child(_content_scroll)
	root.resized.connect(_queue_compact_layout)
	root.visibility_changed.connect(_queue_compact_layout)
	root.visibility_changed.connect(func() -> void:
		if not root.visible and is_instance_valid(about_view): _return_to_settings()
	)
	column.minimum_size_changed.connect(_queue_compact_layout)
	_queue_compact_layout()


func _open_about() -> void:
	if not is_instance_valid(about_view):
		about_view = AboutLicensesView.new()
		root.add_child(about_view)
		about_view.closed.connect(_return_to_settings)
	_card.hide()
	about_view.show()
	about_view.show_home()


func _return_to_settings() -> void:
	if is_instance_valid(about_view): about_view.hide()
	_card.show()
	_queue_compact_layout()


func handle_back() -> bool:
	if is_instance_valid(about_view) and about_view.visible:
		about_view.navigate_back()
		return true
	return false


func _queue_compact_layout() -> void:
	if _layout_queued:
		return
	_layout_queued = true
	_update_compact_layout.call_deferred()


func _update_compact_layout() -> void:
	_layout_queued = false
	if not is_instance_valid(root) or not root.is_inside_tree() or root.size.y <= 0.0:
		return
	# Reserve the same paragraph space in both languages at the actual width.
	# Switching CS/EN must not shift every control below the introduction.
	if _intro.size.x > 0.0:
		if GameLocale.translation == null: GameLocale.initialize()
		var paragraph_height := 0.0
		for caption in [_intro.text, GameLocale.translation.resolve(_intro.text)]:
			var measured := FontSemiBold.get_multiline_string_size(caption, HORIZONTAL_ALIGNMENT_CENTER, _intro.size.x, 13)
			var line_count := maxi(1, ceili(measured.y / FontSemiBold.get_height(13)))
			paragraph_height = maxf(paragraph_height, measured.y + (line_count - 1) * _intro.get_theme_constant("line_spacing"))
		_intro.custom_minimum_size.y = ceilf(paragraph_height)
	var natural_height := _column.get_combined_minimum_size().y
	if _compact_layout:
		natural_height += 10.0 + _close_button.get_combined_minimum_size().y
	var legacy_bottom := maxf(root.size.y * 0.835, root.size.y * 0.145 + natural_height + 32.0)
	var needs_scroll := legacy_bottom > root.size.y - 16.0
	if needs_scroll != _compact_layout:
		_compact_layout = needs_scroll
		if needs_scroll:
			_column.reparent(_content_scroll, false)
			_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_close_button.reparent(_compact_column, false)
			_compact_column.visible = true
		else:
			_close_button.reparent(_column, false)
			_column.reparent(_card, false)
			_compact_column.visible = false
			_content_scroll.scroll_vertical = 0
	_card.set_anchor(SIDE_TOP, 0.04 if needs_scroll else 0.145)
	_card.set_anchor(SIDE_BOTTOM, 0.96 if needs_scroll else 0.835)
	_card.offset_top = 0.0
	_card.offset_bottom = 0.0
	root.set_meta("compact_scroll_layout", needs_scroll)


func _settings_toggle_button(title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(0, 64)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", FontExtraBold)
	button.add_theme_font_size_override("font_size", 13)
	button.toggled.connect(callback)
	button.set_meta("touch_target_min_height", 64)
	return button


func _settings_slider_title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", FontExtraBold)
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", ComicUITheme.NAVY)
	return label


func _settings_slider(callback: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 5.0
	slider.custom_minimum_size.y = 46
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(callback)
	slider.set_meta("touch_target_min_height", 46)
	return slider
