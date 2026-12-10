extends VBoxContainer
## This entry exists only when UMP requires it. It never requests an ad or a reward.
const SageSkin := preload("res://scripts/ui/sage_game_skin.gd")
const Bold := preload("res://assets/fonts/Poppins-ExtraBold.ttf")
const Body := preload("res://assets/fonts/Poppins-SemiBold.ttf")

var ads: RefCounted = preload("res://scripts/services/wheel_rewarded_ads.gd").new()
var action: Button
var message: Label
var _tick := 0.0
var _local_failure := false


func _ready() -> void:
	name = "AdPrivacyOptions"
	set_meta("component", "ad_privacy_options_v1")
	add_theme_constant_override("separation", 8)
	action = Button.new()
	action.text = "SOUKROMÍ REKLAM"
	action.custom_minimum_size.y = 56
	action.focus_mode = Control.FOCUS_NONE
	action.add_theme_font_override("font", Bold)
	action.add_theme_font_size_override("font_size", 14)
	for state in ["normal", "hover", "pressed", "disabled"]:
		action.add_theme_stylebox_override(state, SageSkin.box("cream" if state == "hover" else "sage", 12))
		action.add_theme_color_override("font_" + ("color" if state == "normal" else state + "_color"), SageSkin.INK)
	action.set_meta("touch_target_min_height", 56)
	action.pressed.connect(_open_options)
	add_child(action)
	message = Label.new()
	message.add_theme_font_override("font", Body)
	message.add_theme_font_size_override("font_size", 12)
	message.add_theme_color_override("font_color", SageSkin.INK)
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(message)
	refresh()


func _process(delta: float) -> void:
	_tick += delta
	# Check the parent because this entry itself is hidden until UMP requires it.
	if _tick < 0.25 or not get_parent().is_visible_in_tree(): return
	_tick = 0.0
	refresh()


func refresh() -> void:
	var state: Dictionary = ads.state()
	visible = bool(state.get("privacy_required", false))
	var phase := str(state.get("privacy_status", "idle"))
	action.disabled = phase in ["checking", "loading_form", "form", "options"] or not str(state.get("id", "")).is_empty()
	message.visible = _local_failure or (phase == "failed" and bool(state.get("privacy_error", false)))
	message.text = "Volby soukromí se nepodařilo otevřít. Zkus to znovu."


func _open_options() -> void:
	if not is_visible_in_tree() or action.disabled: return
	_local_failure = not ads.show_privacy_options()
	refresh()
