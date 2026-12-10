extends RefCounted
## Additive catalog coverage for a new species, including old saves and storage.
const Catalog := preload("res://scripts/plant_catalog_repository.gd")
const Presentation := preload("res://scripts/plant_presentation_catalog.gd")
const SPECIES_ID := "laurus_nobilis"


static func run(host: SceneTree) -> void:
	var catalog := Catalog.new().load_catalog()
	host._check(catalog.size() == 12 and catalog.has(SPECIES_ID), "Bobkový list je dvanáctý datový druh")
	if not catalog.has(SPECIES_ID):
		return
	var session := GameSession.new(catalog)
	host._check(session.get_seed_count(SPECIES_ID) == 0 and not session.is_species_discovered(SPECIES_ID), "Bobkový list na nové hře nevytváří semena ani falešné objevení")
	var price := int(catalog[SPECIES_ID].seed_price)
	var coins_before := session.coins
	var stock_before := session.get_shop_stock(session.get_shop_seed_item_id(SPECIES_ID))
	host._check(not session.buy_seed(SPECIES_ID) and session.coins == coins_before and session.get_shop_stock(session.get_shop_seed_item_id(SPECIES_ID)) == stock_before, "Zámek bobkového listu před úrovní 5 nespotřebuje mince ani denní sklad")
	session.xp = 400
	session.coins = 200
	session.intro_completed = true
	session.journey_completed = true
	session.journey_reward_claimed = true
	session.guided_tutorial_enabled = false
	host._check(session.buy_seed(SPECIES_ID) and session.coins == 200 - price and session.get_seed_count(SPECIES_ID) == 1 and session.is_species_discovered(SPECIES_ID), "Odemčený bobkový list lze koupit za vlastní cenu a objeví se ve sbírce")
	host._check(session.plant_seed(SPECIES_ID) and session.plant.get_species_id() == SPECIES_ID and session.get_seed_count(SPECIES_ID) == 0, "Sázení bobkového listu spotřebuje jeho semínko a použije jeho profil")
	var planted_save := session.to_dict()
	var restored := GameSession.new(catalog)
	restored.from_dict(planted_save)
	host._check(restored.plant.get_species_id() == SPECIES_ID and restored.plant.stage == session.plant.stage and restored.coins == session.coins and restored.is_species_discovered(SPECIES_ID), "Rozsazený bobkový list i jeho inventář a objevení přežijí uložení")
	var plant: PlantSimulation = restored.plant
	plant.stage = PlantSimulation.Stage.MATURE
	plant.growth_percent = 100.0
	plant.health = 98.0
	plant.moisture = 48.0
	plant.nutrients = 44.0
	host._check(restored.harvest() and restored.plant.stage == PlantSimulation.Stage.HARVESTED and restored.plant.fresh_harvest_g > 0, "Bobkový list dává skutečnou sklizeň podle svého profilu")
	host._check(restored.start_drying() and restored.plants[0].stage == PlantSimulation.Stage.EMPTY and restored.selected_plant_index >= GameSession.MAX_PLANT_SLOTS and restored.plant.get_species_id() == SPECIES_ID, "Sušení bobkového listu uvolní květináč a přesune správný druh do skladu")
	restored.plant.advance(restored.plant.get_drying_target_seconds() + 1.0)
	host._check(restored.plant.stage == PlantSimulation.Stage.DRY and restored.package_harvest(), "Sušený bobkový list lze zabalit běžnou akcí")
	var value := restored.get_sale_value()
	var pre_sale_coins := restored.coins
	host._check(value > 0 and restored.sell_harvest() and restored.coins == pre_sale_coins + value, "Prodej bobkového listu vyplatí hodnotu nové byliny právě jednou")
	var sold_coins := restored.coins
	host._check(not restored.sell_harvest() and restored.coins == sold_coins, "Opakovaný prodej bobkového listu nevytváří další mince")

	var old_catalog := catalog.duplicate(true)
	old_catalog.erase(SPECIES_ID)
	var old_session := GameSession.new(old_catalog)
	old_session.coins = 137
	old_session.xp = 255
	old_session.set_seed_count("salvia_officinalis", 4)
	var old_save := old_session.to_dict()
	var migrated := GameSession.new(catalog)
	migrated.from_dict(old_save)
	host._check(migrated.coins == 137 and migrated.xp == 255 and migrated.get_seed_count("salvia_officinalis") == 4 and migrated.get_seed_count(SPECIES_ID) == 0 and not migrated.is_species_discovered(SPECIES_ID), "Starší jedenáctidruhové uložení doplní bobkový list bez změny mincí, XP a původních zásob")
	host._check(migrated.get_species_progress(SPECIES_ID).harvests == 0 and migrated.get_species_progress(SPECIES_ID).claimed_tier == 1 and not migrated.can_claim_mastery_reward(SPECIES_ID), "Starší uložení nepřipíše nové bylině mistrovství ani vyzvednuté odměny")
	var presentation := Presentation.new()
	var texture_paths := {}
	for state in ["seed", "sprout", "young", "mature", "sick", "harvest_ready"]:
		var texture := presentation.species_stage_texture(SPECIES_ID, state)
		host._check(texture != null and texture.get_size() == Vector2(570, 640), "Bobkový list má vlastní úplnou texturu stavu " + state)
		if texture != null:
			texture_paths[texture.resource_path] = true
	host._check(texture_paths.size() == 6, "Všech šest stavů bobkového listu používá vlastní obrázek")
	host._check(GameLocale.text("Bobkový list") == ("Bay leaf" if GameLocale.language == "en" else "Bobkový list"), "Název bobkového listu používá zvolený jazyk")
