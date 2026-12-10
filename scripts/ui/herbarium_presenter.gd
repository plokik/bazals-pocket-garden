class_name HerbariumPresenter
extends RefCounted

const ComicUITheme := preload("res://scripts/ui/comic_ui.gd")
const PaintedDetailArt := preload("res://scripts/ui/plant_detail_painted_assets.gd")
const KeeperPortrait := preload("res://assets/ui/herbarium/grandma_rozarka_v1.png")
const Greenhouse := preload("res://assets/ui/greenhouse/greenhouse_interior_phase130_two_boxes_v1.png")
const FontBold := preload("res://assets/fonts/Poppins-ExtraBold.ttf")
const FontBody := preload("res://assets/fonts/Poppins-SemiBold.ttf")
const GLASSES_RIM := Vector2(0.582, 0.242)

var summary_label: Label
var status_label: Label
var collection_summary_label: Label
var mastery_summary_label: Label
var species_cards: Dictionary = {}


var header_summaries: HBoxContainer
var _glasses_glint: Polygon2D
var _glasses_glint_tween: Tween


func build_header(close: Button, collection: Label, mastery: Label) -> PanelContainer:
	var header := PanelContainer.new()
	header.set_meta("component", "painted_herbarium_keeper_header_v1")
	header.add_theme_stylebox_override("panel", PaintedDetailArt.box("sage", 10.0))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 5)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(stack)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(row)
	var book := _picture(PaintedDetailArt.texture("book"))
	book.custom_minimum_size = Vector2(58, 30)
	book.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(book)
	var title := _keeper_label("HERBÁŘ", FontBold, 18, ComicUITheme.NAVY)
	title.set_meta("component", "painted_herbarium_dynamic_title_phase155_v1")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	row.add_child(close)

	header_summaries = HBoxContainer.new()
	header_summaries.add_theme_constant_override("separation", 12)
	header_summaries.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(header_summaries)
	for label in [collection, mastery]:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_summaries.add_child(label)
	return header


func set_header_collection_visible(collection: bool) -> void:
	header_summaries.visible = collection


func build_keeper_welcome(browse: Button) -> Control:
	var welcome := VBoxContainer.new()
	welcome.set_meta("component", "herbarium_martina_welcome_v1")
	welcome.add_theme_constant_override("separation", 9)
	welcome.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var stage := PanelContainer.new()
	stage.set_meta("component", "herbarium_martina_stage_v1")
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.add_theme_stylebox_override("panel", PaintedDetailArt.box("wood", 7.0))
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	welcome.add_child(stage)
	var illustration := Control.new()
	illustration.clip_contents = true
	illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(illustration)

	var plants := AtlasTexture.new()
	plants.atlas = Greenhouse
	# Keep the greenhouse windows and the plants above the beds.
	plants.region = Rect2(Vector2.ZERO, Greenhouse.get_size() * Vector2(1.0, 0.389))
	plants.filter_clip = true
	var scene := _picture(plants)
	scene.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	illustration.add_child(scene)
	var shade := ColorRect.new()
	shade.color = Color("#293b2b", 0.30)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	illustration.add_child(shade)

	var portrait := _picture(KeeperPortrait)
	portrait.set_meta("component", "herbarium_martina_hero_portrait_v1")
	illustration.add_child(portrait)
	_glasses_glint = _build_glasses_glint()
	portrait.add_child(_glasses_glint)
	illustration.resized.connect(_fit_keeper_portrait.bind(illustration, portrait))
	welcome.visibility_changed.connect(func() -> void:
		if not welcome.is_visible_in_tree():
			stop_glasses_glint()
	)

	var note := PanelContainer.new()
	note.set_meta("component", "herbarium_martina_greeting_v1")
	note.add_theme_stylebox_override("panel", PaintedDetailArt.box("cream", 12.0))
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	welcome.add_child(note)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 6)
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	note.add_child(copy)
	var name_label := _keeper_label("BABIČKA MARTINA", FontBold, 19, ComicUITheme.NAVY)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	copy.add_child(name_label)
	var greeting := _keeper_label(
		"Vítej u mě v herbáři! Chceš vědět, co které bylince svědčí? Ráda ti poradím.",
		FontBody, 12, ComicUITheme.INK
	)
	greeting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	copy.add_child(greeting)
	browse.set_meta("component", "herbarium_browse_button_v1")
	browse.set_meta("touch_target_min_height", 58)
	browse.custom_minimum_size.y = 58.0
	browse.add_theme_font_override("font", FontBold)
	browse.add_theme_font_size_override("font_size", 13)
	browse.add_theme_color_override("font_color", ComicUITheme.NAVY)
	browse.add_theme_color_override("font_hover_color", ComicUITheme.NAVY)
	browse.add_theme_color_override("font_pressed_color", ComicUITheme.NAVY)
	browse.add_theme_stylebox_override("normal", PaintedDetailArt.box("sage", 7.0))
	for state in ["hover", "pressed", "focus"]:
		browse.add_theme_stylebox_override(state, PaintedDetailArt.box("teal", 7.0))
	copy.add_child(browse)
	return welcome


func _fit_keeper_portrait(stage: Control, portrait: TextureRect) -> void:
	var extent := minf(stage.size.x * 0.99, stage.size.y)
	portrait.size = Vector2(extent, extent)
	portrait.position = (stage.size - portrait.size) * Vector2(0.5, 0.63)
	_glasses_glint.position = portrait.size * GLASSES_RIM
	_glasses_glint.scale = Vector2.ONE * clampf(extent / 290.0, 0.8, 1.25)


func _build_glasses_glint() -> Polygon2D:
	var star := Polygon2D.new()
	star.polygon = PackedVector2Array([
		Vector2(0, -9), Vector2(1.35, -1.45), Vector2(6, 0), Vector2(1.35, 1.45),
		Vector2(0, 9), Vector2(-1.35, 1.45), Vector2(-6, 0), Vector2(-1.35, -1.45),
	])
	star.color = Color("#fff8da")
	star.antialiased = true
	star.hide()
	var gradient := Gradient.new()
	gradient.set_color(0, Color("#ffe09cbd"))
	gradient.set_color(1, Color("#ffcb7000"))
	var halo := GradientTexture2D.new()
	halo.gradient = gradient
	halo.width = 28
	halo.height = 28
	halo.fill = GradientTexture2D.FILL_RADIAL
	halo.fill_from = Vector2(0.5, 0.5)
	halo.fill_to = Vector2(1.0, 0.5)
	var glow := Sprite2D.new()
	glow.texture = halo
	glow.show_behind_parent = true
	star.add_child(glow)
	return star


func play_glasses_glint(reduced_motion: bool) -> void:
	stop_glasses_glint()
	_glasses_glint.modulate.a = 0.0
	_glasses_glint.show()
	_glasses_glint_tween = _glasses_glint.create_tween().set_trans(Tween.TRANS_SINE)
	_glasses_glint_tween.tween_interval(0.12)
	_glasses_glint_tween.tween_property(_glasses_glint, "modulate:a", 0.46 if reduced_motion else 0.94, 0.12)
	_glasses_glint_tween.tween_property(_glasses_glint, "modulate:a", 0.0, 0.32)
	_glasses_glint_tween.tween_callback(_glasses_glint.hide)


func stop_glasses_glint() -> void:
	if _glasses_glint_tween != null:
		_glasses_glint_tween.kill()
		_glasses_glint_tween = null
	_glasses_glint.hide()


func _picture(texture: Texture2D) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return picture


func build_species_tile(button: Button, texture: Texture2D) -> Dictionary:
	button.custom_minimum_size.y = 118
	button.set_meta("component", "herbarium_species_tile_v1")
	button.set_meta("touch_target_min_height", 118)
	var colors := {"normal": "sage", "hover": "teal", "pressed": "teal", "focus": "teal"}
	for state in colors:
		button.add_theme_stylebox_override(state, PaintedDetailArt.box(colors[state], 5.0))

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 10.0
	column.offset_top = 9.0
	column.offset_right = -10.0
	column.offset_bottom = -8.0
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(column)
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(picture)
	var caption := _keeper_label("", FontBold, 10, ComicUITheme.NAVY)
	caption.custom_minimum_size.y = 28
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.max_lines_visible = 2
	column.add_child(caption)

	var cue := _keeper_label("›", FontBold, 16, Color("#476b33"))
	cue.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	cue.offset_left = -29
	cue.offset_right = -9
	cue.offset_top = 8
	cue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.add_child(cue)
	return {"button": button, "picture": picture, "caption": caption, "cue": cue}


func refresh_species_tiles(tiles: Dictionary, game_session: GameSession) -> void:
	for species_id in tiles:
		var tile: Dictionary = tiles[species_id]
		var discovered := game_session.is_species_discovered(species_id)
		var can_claim := discovered and game_session.can_claim_mastery_reward(species_id)
		var profile := game_session.get_plant_profile(species_id)
		var caption := str(profile.get("display_name", "Bylinka")).to_upper() if discovered else "NEOBJEVENO"
		(tile.caption as Label).text = caption
		(tile.button as Button).tooltip_text = caption
		(tile.picture as TextureRect).modulate = Color.WHITE if discovered else Color("#334637", 0.32)
		var cue := tile.cue as Label
		cue.text = "★" if can_claim else "›"
		cue.add_theme_color_override("font_color", Color("#9d601b") if can_claim else Color("#476b33"))
		cue.visible = discovered


func _keeper_label(caption: String, font: Font, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func bind(summary: Label, status: Label, cards: Dictionary, collection_summary: Label = null, mastery_summary: Label = null) -> void:
	summary_label = summary
	status_label = status
	species_cards = cards
	collection_summary_label = collection_summary
	mastery_summary_label = mastery_summary


func is_bound() -> bool:
	return summary_label != null and status_label != null and not species_cards.is_empty()


func refresh(game_session: GameSession) -> void:
	if not is_bound():
		return
	var total_tiers := 0
	var claimable := 0
	for species_id in game_session.get_collection_species_ids():
		var card: Dictionary = species_cards.get(species_id, {})
		if card.is_empty():
			continue
		var discovered := game_session.is_species_discovered(species_id)
		var profile := game_session.get_plant_profile(species_id)
		var rarity := game_session.get_species_rarity_definition(species_id)
		var rarity_stars := maxi(1, int(rarity.get("stars", 1)))
		var rarity_color := Color(str(rarity.get("color_hex", "#76D91D")))
		(card.name as Label).text = str(profile.get("display_name", "Bylinka")).to_upper() if discovered else "NEOBJEVENÁ BYLINKA"
		(card.icon as TextureRect).modulate = Color.WHITE if discovered else Color("#24343d", 0.28)
		(card.rarity as Label).text = "%s  ·  %s" % ["★".repeat(rarity_stars), str(rarity.get("label", "BĚŽNÁ"))]
		(card.rarity as Label).add_theme_color_override("font_color", rarity_color.darkened(0.28))
		var progress := game_session.get_species_progress(species_id)
		var tier := game_session.get_mastery_tier(species_id)
		var tier_data := game_session.get_mastery_tier_data(tier)
		var claim_button := card.claim as Button
		var can_claim := discovered and game_session.can_claim_mastery_reward(species_id)
		claim_button.disabled = not can_claim
		claim_button.visible = discovered
		(card.rarity as Label).visible = discovered
		(card.rank as Label).visible = discovered
		(card.progress as ProgressBar).visible = discovered
		var card_panel := card.get("panel") as PanelContainer
		if card_panel != null:
			card_panel.custom_minimum_size.y = 0.0 if not discovered else 374.0
		var stats_frame := card.get("stats_frame") as PanelContainer
		if stats_frame != null:
			stats_frame.visible = discovered
		var goal_label := card.get("goal") as Label
		if goal_label != null:
			goal_label.visible = discovered
		var care_heading := card.get("care_heading") as Label
		if care_heading != null:
			care_heading.visible = discovered
		if not discovered:
			(card.rank as Label).text = "JEŠTĚ NEOBJEVENO"
			(card.progress as ProgressBar).value = 0.0
			(card.overview as Label).text = "Získej semínko a druh se v herbáři odhalí."
			var hidden_behavior_label := card.get("behavior") as Label
			if hidden_behavior_label != null:
				hidden_behavior_label.text = ""
				hidden_behavior_label.visible = false
			(card.stats as Label).text = "SBÍRKA ČEKÁ NA PRVNÍ SEMÍNKO"
			(card.goal as Label).text = "Nové druhy může nabídnout pan Kořínek nebo budoucí herní odměny."
			claim_button.text = "NEJDŘÍV OBJEVIT"
			_style_reward_button(claim_button, false)
			continue
		total_tiers += tier
		(card.rank as Label).text = "HODNOST %d/5 · %s" % [tier, str(tier_data.get("title", ""))]
		(card.progress as ProgressBar).value = game_session.get_mastery_progress_ratio(species_id) * 100.0
		(card.overview as Label).text = str(profile.get("knowledge_intro", ""))
		var behavior_definitions := game_session.get_species_behavior_definitions(species_id)
		var behavior_lines := PackedStringArray()
		for behavior_definition in behavior_definitions:
			if not behavior_definition is Dictionary:
				continue
			var definition: Dictionary = behavior_definition
			var behavior_label := str(definition.get("label", "VLASTNOST")).strip_edges()
			var behavior_description := str(definition.get("description", definition.get("compact_description", ""))).strip_edges()
			behavior_lines.append("• %s%s" % [behavior_label, " — " + behavior_description if not behavior_description.is_empty() else ""])
		var behavior_label_node := card.get("behavior") as Label
		if behavior_label_node != null:
			behavior_label_node.visible = not behavior_lines.is_empty()
			behavior_label_node.text = "VLASTNOST\n%s" % "\n".join(behavior_lines) if not behavior_lines.is_empty() else ""
		(card.stats as Label).text = "SKLIZNĚ %d  ·  NEJLEPŠÍ KVALITA %d %%\nZAKÁZKY %d  ·  CELKEM %.1f g" % [
			int(progress.get("harvests", 0)), roundi(float(progress.get("best_quality", 0.0)) * 100.0), int(progress.get("orders_completed", 0)), float(progress.get("total_dry_g", 0.0))]
		(card.goal as Label).text = game_session.get_mastery_goal_text(species_id)
		if can_claim:
			claimable += 1
			var reward := game_session.get_mastery_tier_data(int(progress.get("claimed_tier", 1)) + 1)
			claim_button.text = "VYZVEDNOUT · %d MINCÍ · %d XP%s" % [int(reward.get("coins", 0)), int(reward.get("xp", 0)), " · %d× SEMÍNKO" % int(reward.get("seeds", 0)) if int(reward.get("seeds", 0)) > 0 else ""]
		else:
			claim_button.text = "VŠECHNY ODMĚNY VYZVEDNUTY" if tier >= GameSession.MASTERY_TIERS.size() else "DALŠÍ ODMĚNA PO SPLNĚNÍ CÍLE"
		_style_reward_button(claim_button, can_claim)
	var species_count := game_session.get_collection_species_ids().size()
	var discovered_count := game_session.get_discovered_species_count()
	var completion_percent := game_session.get_collection_completion_percent()
	var waiting_text := "   ·   %d ODMĚNA ČEKÁ" % claimable if claimable == 1 else ("   ·   %d ODMĚNY ČEKAJÍ" % claimable if claimable > 1 else "")
	summary_label.text = "SBÍRKA  %d/%d DRUHŮ   ·   %d%%   ·   MISTROVSTVÍ  %d/%d%s" % [discovered_count, species_count, completion_percent, total_tiers, species_count * GameSession.MASTERY_TIERS.size(), waiting_text]
	if collection_summary_label != null:
		collection_summary_label.text = "SBÍRKA\n%d/%d DRUHŮ · %d%%" % [discovered_count, species_count, completion_percent]
	if mastery_summary_label != null:
		var short_waiting := " · %d ČEKÁ" % claimable if claimable > 0 else ""
		mastery_summary_label.text = "MISTROVSTVÍ\n%d/%d%s" % [total_tiers, species_count * GameSession.MASTERY_TIERS.size(), short_waiting]


func _style_reward_button(button: Button, can_claim: bool) -> void:
	if not bool(button.get_meta("herbarium_painted_reward_v2", false)):
		ComicUITheme.apply_button(button, ComicUITheme.GREEN if can_claim else Color("#74848b"), ComicUITheme.INK if can_claim else ComicUITheme.CREAM, 13)
		return
	var surface := "sage" if can_claim else "cream"
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, PaintedDetailArt.box(surface, 4.0))
	button.add_theme_color_override("font_color", ComicUITheme.NAVY)
	button.add_theme_color_override("font_hover_color", ComicUITheme.NAVY)
	button.add_theme_color_override("font_pressed_color", ComicUITheme.NAVY)
	button.add_theme_color_override("font_disabled_color", Color("#4d594e"))


func show_intro() -> void:
	if status_label != null:
		status_label.text = "Každá bylinka má vlastní postup. Odměny se vyzvedávají po jedné."


func show_reward_locked() -> void:
	if status_label != null:
		status_label.text = "Nejdřív splň další mistrovský cíl."


func show_reward_claimed(species_name: String, tier_title: String) -> void:
	if status_label != null:
		status_label.text = "%s: hodnost %s je tvoje. Odměna byla připsána!" % [species_name, tier_title]
