extends RefCounted
## Exercise consent through the production adapter and wheel; no ad SDK/network.

const Ads := preload("res://scripts/services/wheel_rewarded_ads.gd")
const Wheel := preload("res://scripts/fortune_wheel.gd")
const GameFixture := preload("res://tests/grower_leaderboard_test.gd")
const MainFixture := preload("res://tests/compact_game_surfaces_test.gd")
const ModalFixture := preload("res://tests/compact_modal_layout_test.gd")
const SaveFiles := preload("res://tests/teahouse_integration_test.gd")

class FakeNative extends RefCounted:
	var data: Dictionary = {}
	var requests: Array[String] = []
	var acknowledgements: Array[String] = []
	var privacy_requests := 0
	var accept_request := true
	var accept_privacy := true
	var raw_override := ""

	func request(id: String) -> bool:
		requests.append(id)
		if not accept_request: return false
		data = {"id": id, "status": "consent", "earned": false, "ad_visible": false, "privacy_required": false, "privacy_status": "checking", "privacy_error": false}
		return true

	func getState() -> String:
		return raw_override if not raw_override.is_empty() else JSON.stringify(data)

	func acknowledge(id: String) -> void:
		acknowledgements.append(id)
		if data.get("id", "") == id and data.get("status", "") != "showing": data = {}

	func showPrivacyOptions() -> bool:
		privacy_requests += 1
		if not accept_privacy: return false
		data.privacy_status = "options"
		return true


static func _frames(tree: SceneTree, count := 5) -> void:
	for frame in count: await tree.process_frame


static func _snapshot(session: GameSession) -> Dictionary:
	var marker := session.saved_at_unix
	var result := session.to_dict().duplicate(true)
	result.erase("saved_at_unix")
	session.saved_at_unix = marker
	return result


static func _inventory(session: GameSession) -> Dictionary:
	var result := _snapshot(session)
	result.erase("fortune_wheel")
	return result


static func _diagnose(before: Dictionary, after: Dictionary, label: String) -> void:
	if before == after: return
	var changes: Array[Dictionary] = []
	SaveFiles._snapshot_changes(before, after, "", changes)
	print("WHEEL_PRIVACY_STATE_DIFF=" + JSON.stringify({"checkpoint": label, "changes": changes}))


static func _unchanged(session: GameSession, before: Dictionary) -> bool:
	return session.saved_at_unix == before.marker and _snapshot(session) == before.session and SaveFiles._files() == before.files


static func _service(check: Callable) -> void:
	var ads := Ads.new()
	ads.backend = null
	check.call(not ads.available() and not ads.privacy_options_required() and not ads.privacy_busy() and not ads.show_privacy_options(), "Kolo souhlas: bez nativního SDK nejsou dostupné reklamy ani privacy formulář")
	var native := FakeNative.new()
	ads.backend = native
	for status in ["idle", "checking", "loading_form", "form", "options", "ready", "failed"]:
		native.data = {"status": "idle", "privacy_required": true, "privacy_status": status, "privacy_error": status == "failed"}
		check.call(ads.privacy_options_required() and ads.privacy_busy() == (status in ["checking", "loading_form", "form", "options"]) and ads.state().get("privacy_error", false) == (status == "failed"), "Kolo souhlas: skutečný adapter správně rozlišuje privacy stav " + status)
	check.call(native.requests.is_empty() and native.acknowledgements.is_empty() and native.privacy_requests == 0, "Kolo souhlas: čtení privacy stavu samo nespustí reklamu, formulář ani potvrzení odměny")
	native.data = {"status": "idle", "privacy_required": true, "privacy_status": "ready", "privacy_error": false}
	check.call(ads.show_privacy_options() and native.privacy_requests == 1 and ads.privacy_busy() and native.requests.is_empty(), "Kolo souhlas: explicitní privacy volba otevře nativní formulář bez reklamního požadavku")
	native.data.privacy_status = "ready"
	check.call(not ads.privacy_busy() and ads.privacy_options_required(), "Kolo souhlas: návrat z privacy voleb znovu uvolní ovládání")
	# Old native receipts deliberately omit every newly introduced privacy key.
	native.data = {"id": "0123456789abcdef0123456789abcdef", "status": "closed", "earned": true}
	check.call(ads.state() == native.data and not ads.privacy_busy() and not ads.privacy_options_required(), "Kolo souhlas: starý receipt bez privacy polí zůstává beze změny čitelný")
	for raw in ["[]", "null", "\"invalid\""]:
		native.raw_override = raw
		check.call(ads.state().is_empty() and not ads.privacy_busy() and not ads.privacy_options_required(), "Kolo souhlas: neobjektový nativní stav bezpečně nevyžaduje formulář")


static func _scenario(game: Control, modal: Control) -> Dictionary:
	modal.reset_session()
	MainFixture._reset(game)
	var session := GameFixture._session()
	session.fortune_wheel.free_used = true
	game._activate_session(session)
	game._open_player_room()
	modal.set_process(false)
	var native := FakeNative.new()
	var ads := Ads.new()
	ads.backend = native
	modal.ads = ads
	var writes: Array[Dictionary] = []
	modal.persist_override = func() -> bool:
		writes.append(_snapshot(session))
		return true
	modal.open()
	game._refresh_ui()
	return {"session": session, "native": native, "ads": ads, "writes": writes, "before": _snapshot(session), "inventory": _inventory(session)}


static func _start_consent(game: Control, modal: Control, state: Dictionary, check: Callable, label: String) -> Dictionary:
	modal._on_action()
	var wheel: RefCounted = state.session.fortune_wheel
	var reservation: Dictionary = wheel.pending.duplicate(true)
	check.call(not reservation.is_empty() and reservation.get("kind") == "ad" and state.native.requests == [reservation.get("id")] and state.writes.size() == 1, label + ": jeden požadavek nejprve trvale rezervuje jeden pevný výsledek")
	for poll in 4: modal._poll_ad()
	modal.refresh()
	check.call(state.native.data.get("status") == "consent" and modal.busy and not modal.spinning and modal.action.disabled and modal.close_button.disabled and game.fortune_wheel_open, label + ": čekání na souhlas drží kolo aktivní a zakáže oba odchodové ovladače")
	check.call(wheel.pending == reservation and wheel.free_used and wheel.ad_spins == 0 and wheel.remaining() == 2 and _inventory(state.session) == state.inventory and state.writes.size() == 1 and state.native.acknowledgements.is_empty(), label + ": opakované čekání nezmění zásoby, počet tahů ani předčasně nepotvrdí receipt")
	return reservation


static func _no_consumption(state: Dictionary) -> bool:
	var wheel: RefCounted = state.session.fortune_wheel
	return wheel.pending.is_empty() and wheel.free_used and wheel.ad_spins == 0 and wheel.remaining() == 2 and _snapshot(state.session) == state.before


static func _reward_matches(state: Dictionary, reservation: Dictionary) -> bool:
	var reward: Dictionary = Wheel.REWARDS[int(reservation.sector)]
	var expected: Dictionary = state.inventory.duplicate(true)
	match reward.kind:
		"coins": expected.coins += int(reward.amount)
		"food": expected.fertilizer_doses += int(reward.amount)
		"seed": expected.seed_inventory["basil_genovese"] = int(expected.seed_inventory.get("basil_genovese", 0)) + int(reward.amount)
	return _inventory(state.session) == expected


static func _consent_failures(game: Control, modal: Control, check: Callable) -> void:
	for reason in ["request_info_timeout", "request_info_failed", "consent_form_failed", "ads_not_permitted"]:
		var state := _scenario(game, modal)
		var reservation := _start_consent(game, modal, state, check, "Kolo souhlas " + reason)
		modal.action.pressed.emit()
		modal._on_action()
		modal.close()
		var consumed: bool = game._consume_mobile_back_navigation()
		check.call(consumed and game.fortune_wheel_open and modal.overlay.visible and modal.busy and state.native.requests.size() == 1 and state.session.fortune_wheel.pending == reservation and state.writes.size() == 1, "Kolo souhlas %s: dvojklik, přímé zavření ani systémové Zpět neobejdou čekání" % reason)
		state.native.data.status = "failed"
		state.native.data.privacy_status = "failed"
		state.native.data.privacy_error = true
		state.native.data.failure = reason
		modal._poll_ad()
		modal.refresh()
		check.call(_no_consumption(state) and not modal.busy and not modal.spinning and not modal.action.disabled and not modal.close_button.disabled and game.fortune_wheel_open, "Kolo souhlas %s: terminální selhání vrátí celý tah a původní zásoby" % reason)
		check.call(state.native.acknowledgements == [reservation.id] and state.native.data.is_empty() and state.writes.size() == 2, "Kolo souhlas %s: uloží pouze rezervaci a její zrušení, potom potvrdí právě odpovídající receipt" % reason)
		var after := _snapshot(state.session)
		modal._poll_ad()
		check.call(_snapshot(state.session) == after and state.writes.size() == 2, "Kolo souhlas %s: další poll neodečte tah ani znovu neukládá" % reason)


static func _unavailable_and_cancel(game: Control, modal: Control, check: Callable) -> void:
	var state := _scenario(game, modal)
	state.ads.backend = null
	modal.refresh()
	modal._on_action()
	check.call(modal.action.disabled and _no_consumption(state) and state.writes.is_empty(), "Kolo souhlas: chybějící SDK nezaloží ani rezervaci a nic nespotřebuje")
	state = _scenario(game, modal)
	state.native.accept_request = false
	modal._on_action()
	check.call(_no_consumption(state) and not modal.busy and state.native.requests.size() == 1 and state.writes.size() == 2, "Kolo souhlas: odmítnutý nativní request vrátí uloženou rezervaci bez odměny či spotřeby")
	state = _scenario(game, modal)
	var reservation := _start_consent(game, modal, state, check, "Kolo souhlas zrušení loading")
	state.native.data.status = "loading"
	state.native.data.privacy_status = "ready"
	modal._poll_ad()
	modal.refresh()
	check.call(modal.busy and modal.action.disabled and not modal.close_button.disabled and state.session.fortune_wheel.pending == reservation and _inventory(state.session) == state.inventory, "Kolo souhlas: přechod na loading dovolí zrušení a stále nic neodmění")
	var consumed: bool = game._consume_mobile_back_navigation()
	check.call(consumed and not game.fortune_wheel_open and not modal.busy and _no_consumption(state) and state.native.acknowledgements == [reservation.id], "Kolo souhlas: Zpět po přechodu na loading zruší reklamu bez ztráty tahu")


static func _earned_once(tree: SceneTree, game: Control, modal: Control, check: Callable) -> void:
	var state := _scenario(game, modal)
	var reservation := _start_consent(game, modal, state, check, "Kolo souhlas earned")
	for status in ["loading", "showing"]:
		state.native.data.status = status
		state.native.data.ad_visible = status == "showing"
		state.native.data.privacy_status = "ready"
		modal._poll_ad()
		modal.refresh()
		check.call(modal.busy and not modal.spinning and state.session.fortune_wheel.pending == reservation and state.session.fortune_wheel.ad_spins == 0 and _inventory(state.session) == state.inventory and state.writes.size() == 1, "Kolo souhlas: přechod na %s bez earned ještě nemění výsledek ani zásoby" % status)
	state.native.data.earned = true
	modal._poll_ad()
	var awarded := _snapshot(state.session)
	for duplicate in 3: modal._poll_ad()
	check.call(state.session.fortune_wheel.pending.is_empty() and state.session.fortune_wheel.ad_spins == 1 and state.session.fortune_wheel.remaining() == 1 and state.session.fortune_wheel.last_receipt == reservation.id and _reward_matches(state, reservation), "Kolo souhlas: earned po consent→loading→showing připíše přesně rezervovanou odměnu a jediný reklamní tah")
	check.call(_snapshot(state.session) == awarded and state.writes.size() == 2 and modal.busy and not modal.spinning, "Kolo souhlas: duplicitní earned během showing nic nepřidá, neukládá a čeká s animací na zavření reklamy")
	state.native.data.status = "closed"
	state.native.data.ad_visible = false
	modal._poll_ad()
	await tree.create_timer(.25).timeout
	_diagnose(awarded, _snapshot(state.session), "earned-animation")
	check.call(not modal.busy and not modal.spinning and modal.deferred_result.is_empty() and _snapshot(state.session) == awarded and state.native.data.is_empty(), "Kolo souhlas: zavření reklamy dokončí jednu animaci bez další odměny")
	state.native.data = {"id": reservation.id, "status": "closed", "earned": true}
	modal._poll_ad()
	check.call(_snapshot(state.session) == awarded and state.writes.size() == 2 and state.native.data.is_empty(), "Kolo souhlas: opožděný původní receipt stejné identity již připsanou odměnu nezopakuje")


static func _legacy_receipt(tree: SceneTree, game: Control, modal: Control, check: Callable) -> void:
	var state := _scenario(game, modal)
	var wheel: RefCounted = state.session.fortune_wheel
	check.call(wheel.reserve("ad", Time.get_unix_time_from_system(), modal._persist), "Kolo souhlas legacy: připravená existující uložená reklamní rezervace")
	var reservation: Dictionary = wheel.pending.duplicate(true)
	var restored := GameFixture._session()
	restored.from_dict(state.session.to_dict())
	game._activate_session(restored)
	state.session = restored
	modal.persist_override = func() -> bool:
		state.writes.append(_snapshot(restored))
		return true
	game._open_player_room()
	modal.open()
	# A pre-UMP receipt must finish a restored reservation without new consent.
	state.native.data = {"id": reservation.id, "status": "closed", "earned": true}
	modal._poll_ad()
	await tree.create_timer(.25).timeout
	if not _reward_matches(state, reservation):
		_diagnose(state.inventory, _inventory(restored), "legacy-inventory")
	check.call(restored.fortune_wheel.pending.is_empty() and restored.fortune_wheel.ad_spins == 1 and restored.fortune_wheel.last_receipt == reservation.id and _reward_matches(state, reservation) and state.native.requests.is_empty() and state.native.privacy_requests == 0, "Kolo souhlas legacy: obnovenou rezervaci dokončí starý receipt bez privacy klíčů, nové reklamy či formuláře")
	var after := _snapshot(restored)
	state.native.data = {"id": reservation.id, "status": "closed", "earned": true}
	modal._poll_ad()
	check.call(_snapshot(restored) == after and state.writes.size() == 2, "Kolo souhlas legacy: ani opakování obnoveného starého receiptu nic znovu nepřidá")


static func _receipt_wait(tree: SceneTree, game: Control, modal: Control, check: Callable) -> void:
	var state := _scenario(game, modal)
	var reservation := _start_consent(game, modal, state, check, "Kolo nativní zápis")
	state.native.data.status = "receipt"
	state.native.data.ad_visible = true
	state.native.data.privacy_status = "ready"
	state.native.data.earned = false
	for poll in 4: modal._poll_ad()
	modal.refresh()
	modal._on_action()
	var consumed: bool = game._consume_mobile_back_navigation()
	check.call(consumed and game.fortune_wheel_open and modal.busy and not modal.spinning and modal.action.disabled and modal.close_button.disabled and state.session.fortune_wheel.pending == reservation and state.session.fortune_wheel.ad_spins == 0 and _inventory(state.session) == state.inventory and state.writes.size() == 1 and state.native.acknowledgements.is_empty(), "Kolo nativní zápis: receipt bez durable earned blokuje dvojklik i Zpět bez odměny, spotřeby či zrušení")
	state.native.data.erase("ad_visible")
	modal.refresh()
	modal.close()
	check.call(game.fortune_wheel_open and modal.close_button.disabled and state.session.fortune_wheel.pending == reservation and state.writes.size() == 1, "Kolo nativní zápis: bez explicitního ad_visible=false nelze předpokládat zavřenou reklamu")
	state.native.data.ad_visible = false
	modal._poll_ad()
	modal.refresh()
	check.call(modal.busy and modal.action.disabled and not modal.close_button.disabled, "Kolo nativní zápis: po potvrzeném dismiss lze odejít, ale nelze založit další otočení")
	consumed = game._consume_mobile_back_navigation()
	for poll in 3: modal._poll_ad()
	check.call(consumed and not game.fortune_wheel_open and not modal.overlay.visible and not game._is_blocking_modal_open() and modal.busy and state.session.fortune_wheel.pending == reservation and state.session.fortune_wheel.ad_spins == 0 and _inventory(state.session) == state.inventory and state.native.acknowledgements.is_empty() and state.writes.size() == 1, "Kolo nativní zápis: Zpět po dismiss vrátí hru a retry na pozadí zachová rezervaci bez cancel či acknowledge")
	state.native.data.status = "closed"
	state.native.data.earned = true
	modal._poll_ad()
	await tree.create_timer(.25).timeout
	check.call(not modal.busy and not game.fortune_wheel_open and not modal.overlay.visible and state.session.fortune_wheel.ad_spins == 1 and state.session.fortune_wheel.pending.is_empty() and state.session.fortune_wheel.last_receipt == reservation.id and _reward_matches(state, reservation) and state.writes.size() == 2, "Kolo nativní zápis: potvrzený durable receipt na pozadí dokončí původní rezervaci přesně jednou bez znovuotevření kola")
	var after := _snapshot(state.session)
	state.native.data = {"id": reservation.id, "status": "closed", "earned": true}
	modal._poll_ad()
	check.call(_snapshot(state.session) == after and state.writes.size() == 2, "Kolo nativní zápis: opakovaný callback po retry zápisu už odměnu neduplikuje")


static func _mode_captions(game: Control, modal: Control, check: Callable) -> void:
	var previous_language := GameLocale.language
	for language in ["cs", "en"]:
		GameLocale.set_language(language, false)
		for mode in ["missing", "test", "unknown", "production"]:
			var state := _scenario(game, modal)
			if mode != "missing": state.native.data.ads_mode = mode
			var test_caption: bool = mode != "production"
			var offer := "Testovací reklama · odměna po dokončení." if test_caption else "Reklama · odměna po dokončení."
			var loading := "NAČÍTÁM TESTOVACÍ REKLAMU…" if test_caption else "NAČÍTÁM REKLAMU…"
			var translated_offer := "Test ad · reward on completion." if test_caption else "Ad · reward on completion."
			var translated_loading := "LOADING TEST AD…" if test_caption else "LOADING AD…"
			var label := "Kolo popisky %s %s" % [language, mode]
			modal._on_action()
			var reservation: Dictionary = state.session.fortune_wheel.pending.duplicate(true)
			check.call(not reservation.is_empty() and modal.message.text == offer and str(modal.message.tr(modal.message.text)) == (translated_offer if language == "en" else offer), label + ": skutečné zahájení reklamy správně popíše testovací nebo produkční režim")
			# The legacy test backend replaces its whole response on request. Apply
			# the next native status explicitly, including optional build metadata.
			if mode != "missing": state.native.data.ads_mode = mode
			state.native.data.status = "loading"
			modal.refresh()
			check.call(modal.busy and modal.action.disabled and modal.action.text == loading and str(modal.action.tr(modal.action.text)) == (translated_loading if language == "en" else loading), label + ": načítání používá odpovídající CS/EN popisek, chybějící i neznámý režim zachová testovací text")
			for status in ["consent", "receipt"]:
				state.native.data.status = status
				modal.refresh()
				var expected := "NASTAVENÍ SOUKROMÍ…" if status == "consent" else "UKLÁDÁM ODMĚNU…"
				var translated := "PRIVACY SETTINGS…" if status == "consent" else "SAVING REWARD…"
				check.call(modal.action.text == expected and str(modal.action.tr(modal.action.text)) == (translated if language == "en" else expected), label + ": stav " + status + " má stále přednost před reklamním režimem")
			modal.spinning = true
			modal.refresh()
			check.call(modal.action.text == "KOLO SE TOČÍ…" and str(modal.action.tr(modal.action.text)) == ("THE WHEEL IS SPINNING…" if language == "en" else "KOLO SE TOČÍ…"), label + ": animace kola má přednost i před čekajícím receiptem")
			modal.spinning = false
			check.call(state.session.fortune_wheel.pending == reservation and state.session.fortune_wheel.ad_spins == 0 and _inventory(state.session) == state.inventory and state.writes.size() == 1 and state.native.requests.size() == 1 and state.native.acknowledgements.is_empty(), label + ": samotná změna popisků nepřidá odměnu, nespotřebuje tah a neopakuje zápis či reklamu")
	GameLocale.set_language(previous_language, false)


static func _privacy_geometry(tree: SceneTree, controller, view: Control, bounds: Rect2, geometry: Dictionary, key: String, check: Callable) -> void:
	controller._content_scroll.scroll_vertical = 0
	await _frames(tree)
	controller._content_scroll.ensure_control_visible(view.action)
	await _frames(tree)
	var action_rect := MainFixture._rect(view.action)
	var close_rect := MainFixture._rect(controller._close_button)
	var row_layout: Array[Dictionary] = []
	for row: Control in controller._column.get_children():
		if row is Label: row_layout.append({"text": row.text, "height": row.size.y, "lines": row.get_line_count()})
	check.call(view.action.size.y >= 56 and bounds.grow(.5).encloses(action_rect) and ModalFixture._visible_area(view.action).grow(.5).encloses(action_rect) and bounds.grow(.5).encloses(close_rect) and not action_rect.intersects(close_rect), "Soukromí nastavení %s: celé tlačítko i pevné HOTOVO jsou dosažitelné bez překryvu" % key)
	if GameLocale.language == "cs":
		geometry[key] = [action_rect, close_rect]
		geometry[key + "_rows"] = row_layout
	else:
		var same: bool = geometry.has(key) and action_rect.is_equal_approx(geometry[key][0]) and close_rect.is_equal_approx(geometry[key][1])
		if not same: print("WHEEL_PRIVACY_GEOMETRY=" + JSON.stringify({"size": bounds.size, "state": key, "cs": geometry.get(key), "en": [action_rect, close_rect], "scroll": controller._content_scroll.scroll_vertical, "cs_rows": geometry.get(key + "_rows"), "en_rows": row_layout, "error_height": view.message.size.y}))
		check.call(same, "Soukromí nastavení %s: CS a EN zachovají shodnou geometrii tlačítek" % key)


static func _privacy_settings(tree: SceneTree, game: Control, viewport: SubViewport, check: Callable) -> void:
	var previous_language := GameLocale.language
	game.fortune_wheel_modal.reset_session()
	MainFixture._reset(game)
	var session := GameFixture._session()
	game._activate_session(session)
	game._refresh_ui()
	var before := MainFixture._capture(session)
	var controller = game.settings_modal.get_meta("settings_layout_controller")
	var view: Control = game.settings_modal.find_child("AdPrivacyOptions", true, false)
	check.call(view != null and view.get_meta("component", "") == "ad_privacy_options_v1", "Soukromí nastavení: skutečný Main obsahuje nativní privacy komponent uvnitř stávajícího dialogu")
	if view == null: return
	view.set_process(false)
	for dims: Vector2i in [Vector2i(360, 640), Vector2i(432, 960)]:
		var geometry := {}
		viewport.size = dims
		game._apply_safe_area_rect(Rect2(Vector2.ZERO, Vector2(dims)), Vector2(dims), Vector2(dims))
		for language in ["cs", "en"]:
			GameLocale.set_language(language, false)
			var native := FakeNative.new()
			var ads := Ads.new()
			ads.backend = native
			view.ads = ads
			native.data = {"status": "idle", "privacy_required": false, "privacy_status": "idle", "privacy_error": false}
			game._set_settings_modal_open(true)
			view.refresh()
			await _frames(tree)
			view.action.pressed.emit()
			view._open_options()
			check.call(not view.visible and native.privacy_requests == 0 and native.requests.is_empty() and _unchanged(session, before), "Soukromí nastavení %s %s: nevyžadovaná položka zůstane skrytá a nic nespustí ani nezmění" % [dims, language])
			native.data.privacy_required = true
			native.data.privacy_status = "ready"
			view.refresh()
			await _frames(tree)
			check.call(view.is_visible_in_tree() and not view.action.disabled and not view.message.visible, "Soukromí nastavení: vyžadovaná volba je dostupná bez předčasné chybové hlášky")
			await _privacy_geometry(tree, controller, view, Rect2(Vector2.ZERO, Vector2(dims)), geometry, "ready", check)
			await ModalFixture._click(tree, viewport, view.action)
			await _frames(tree)
			view.action.pressed.emit()
			view._open_options()
			check.call(native.privacy_requests == 1 and view.action.disabled and ads.privacy_busy() and native.requests.is_empty(), "Soukromí nastavení: skutečný klik otevře právě jeden formulář a dvojklik jej nezopakuje")
			for phase in ["checking", "loading_form", "form", "options"]:
				native.data.privacy_status = phase
				view.refresh()
				view.action.pressed.emit()
				check.call(view.action.disabled and native.privacy_requests == 1, "Soukromí nastavení: stav %s drží formulář zamčený proti opakování" % phase)
			native.data.privacy_status = "ready"
			for status in ["consent", "loading", "showing", "receipt", "closed"]:
				native.data.id = "0123456789abcdef0123456789abcdef"
				native.data.status = status
				view.refresh()
				view.action.pressed.emit()
				check.call(view.action.disabled and native.privacy_requests == 1, "Soukromí nastavení: nevyrovnaný reklamní token %s brání souběžnému formuláři" % status)
			native.data.erase("id")
			native.data.status = "idle"
			native.data.privacy_status = "failed"
			native.data.privacy_error = true
			view.refresh()
			check.call(view.message.visible and not view.action.disabled, "Soukromí nastavení: SDK chyba zpřístupní čitelnou hlášku a další pokus")
			await _privacy_geometry(tree, controller, view, Rect2(Vector2.ZERO, Vector2(dims)), geometry, "failed", check)
			native.data.privacy_error = false
			view.refresh()
			check.call(not view.message.visible, "Soukromí nastavení: samotný phase failed bez příznaku chyby nevytvoří nepravdivé varování")
			native.accept_privacy = false
			await ModalFixture._click(tree, viewport, view.action)
			await _frames(tree)
			check.call(native.privacy_requests == 2 and view.message.visible and not view.action.disabled, "Soukromí nastavení: synchronně odmítnutý request ukáže chybu a zachová retry")
			native.accept_privacy = true
			await ModalFixture._click(tree, viewport, view.action)
			await _frames(tree)
			check.call(native.privacy_requests == 3 and view.action.disabled and not view.message.visible, "Soukromí nastavení: úspěšné opakování otevře formulář a odstraní předchozí chybu")
			native.data.privacy_status = "ready"
			view.refresh()
			check.call(not view.action.disabled and _unchanged(session, before) and native.requests.is_empty() and native.acknowledgements.is_empty(), "Soukromí nastavení: dokončení voleb nemění profil, předvolby, inventory ani uložené bajty a nepotvrzuje odměnu")
			game._close_settings_modal()
	GameLocale.set_language(previous_language, false)


static func run(tree: SceneTree, check: Callable) -> void:
	_service(check)
	var files := SaveFiles._files()
	var globals := {"blocked": SaveManager.writes_blocked, "status": SaveManager.last_load_status, "message": SaveManager.last_load_message, "saved": SaveManager.last_successful_save_unix, "error": SaveManager.last_save_error_message, "offline": SaveManager.last_load_offline_seconds_applied}
	SaveManager.writes_blocked = false
	var fixture := GameFixture._session()
	check.call(SaveManager.save_session(fixture), "Kolo souhlas: izolovaná platná hra pro skutečný Main")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(432, 960)
	tree.root.add_child(viewport)
	var game = load("res://main.tscn").instantiate()
	viewport.add_child(game)
	await _frames(tree)
	game.set_process(false)
	game.is_garden_handover_active = false
	game.return_to_herbarium_after_handover = false
	game.garden_handover_presenter.reset()
	game._apply_normal_guide_mode()
	MainFixture._reset(game)
	game._activate_session(fixture)
	var modal: Control = game.fortune_wheel_modal
	modal.set_process(false)
	var saved_before := SaveFiles._files()
	_mode_captions(game, modal, check)
	_consent_failures(game, modal, check)
	_unavailable_and_cancel(game, modal, check)
	await _earned_once(tree, game, modal, check)
	await _legacy_receipt(tree, game, modal, check)
	await _receipt_wait(tree, game, modal, check)
	await _privacy_settings(tree, game, viewport, check)
	check.call(SaveFiles._files() == saved_before, "Kolo souhlas: všechny SDK scénáře používají mock zápis a nemění skutečné uložené bajty")
	viewport.queue_free()
	await _frames(tree)
	SaveFiles._restore_files(files)
	SaveManager.writes_blocked = globals.blocked
	SaveManager.last_load_status = globals.status
	SaveManager.last_load_message = globals.message
	SaveManager.last_successful_save_unix = globals.saved
	SaveManager.last_save_error_message = globals.error
	SaveManager.last_load_offline_seconds_applied = globals.offline
