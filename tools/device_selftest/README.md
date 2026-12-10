# Izolovaný QA průchod na zařízení

`device_audit.gd` je přídavný autoload pro samostatnou aplikaci **Bazal QA**. Produkční `project.godot`, skripty, scény ani původní hráčská data se neupravují. Přípravu oddělené kopie vlastní `tools/prepare_device_selftest.py`; do ní patří skript jako `res://qa/device_audit.gd`, před `LocaleBootstrap`. Startovací scéna musí zůstat `res://startup.tscn`.

## Bezpečnostní podmínky

- Název aplikace musí být přesně `Bazal QA`.
- Na Androidu musí existovat feature `device_selftest` a vlastní cesta aplikace musí obsahovat `/com.howtogrow.deviceaudit/`.
- Při desktopové zkoušce musí `APPDATA` **i skutečný user data adresář** obsahovat `device-selftest`. Skript nepřesměrovává profil sám.
- Jakýkoli existující save, preference, report nebo značka předchozího běhu znamená odmítnutí nového testu. Nic se nemaže. Je-li dostupný minulý report/ZIP, zobrazuje se jeho stav a lze jej exportovat.
- Při odmítnutí je pouze startovací uzel QA běhu zbaven skriptu před `_ready`, aby původní startup nezapsal `language.cfg`; zobrazuje se důvod odmítnutí. Povolený čerstvý běh používá původní startup bez změn.

## Co se provádí

Skript pozoruje skutečný startup a obsluhuje viditelné prvky syntetickými `InputEventScreenTouch`/`InputEventScreenDrag` přes `Viewport.push_input(event, true)`. Pro tlačítka zapíná pouze uvnitř této aplikace Godot `Input.emulate_mouse_from_touch`, při ukončení jej vrací. Nevolá přímo herní akční callbacky, nenastavuje postup, nezrychluje čas a nevytváří odměny.

Trasa: tři potvrzení úvodu → první květináč → semeno bazalky → jedno zalití → měření → přirozený růst → sklad → obchod → čajovna → nápověda → jeden spojovací tah → dílna → návrat. Na několika obrazovkách zůstává sedm sekund pro orientační měření. Globální limit je 185 sekund; jednotlivá čekání jsou omezená. Skutečné pozastavení aplikace běh zastaví. Hotový QA strom se pozastaví, aby zůstal zobrazen výsledný stav a export.

`PASSED` znamená pouze splnění kontrol této automatické trasy. Syntetické vstupy **nejsou důkazem fyzického dotyku**. Report výslovně uvádí `NOT_RUN` pro skutečný reproduktor, teplotu/baterii, fyzické dotyky, skutečné uspání/probuzení, reklamní odměny, ochranu produkčního save, dokončení celého pěstebního cyklu, vizuální schválení, kompletní CS/EN průchod a save/reload roundtrip.

## Výstupy a export

- `user://device_audit/report.json`: kontroly, přesné dosažené stavy, akce, chyby, platforma, omezení a časy snímků.
- `user://device_audit/*.png`: snímky původních obrazovek. QA overlay je pro samotný snímek skryt, čekání na `frame_post_draw` má vlastní čtyřsekundový limit.
- `user://device_audit/bazal-device-audit.zip`: pouze tento JSON a tyto snímky; žádný původní ani QA herní save.
- `user://device_audit/run-started.txt`: ochrana před opakováním rozběhnutého testu nad existujícím profilem.
- `user://device_audit/export-receipts.jsonl`: záznam výslovně vyžádaných exportů (výsledek, fáze, počty bajtů a SHA-256); bez celé vybrané cesty nebo soukromého URI. Původní report ani archiv se při exportu nemění.

Výkon je jen `INFO`: intervaly hlavní smyčky po jednotlivých fázích (počet, průměr, p50/p95/p99, maximum), včetně režie overlaye a snímání. Nejde o měření GPU ani schválení výkonu telefonu; nejsou stanoveny umělé PASS limity.

Tlačítko **ULOŽIT QA REPORT (ZIP)** otevírá nativní systémový dialog. Kopíruje vlastní ZIP do uživatelem vybraného souboru pomocí `FileAccess.store_buffer`; nevyžaduje plošné oprávnění k úložišti. Úspěch potvrdí teprve při kladném výsledku zápisu, odpovídající délce a bezchybném opětovném načtení stejného počtu bajtů se shodným SHA-256. Ověřování čte po 64 KiB, aby nevytvářelo další úplnou kopii ZIP v paměti telefonu. Jestliže poskytovatel dokumentu nepovolí zpětné čtení, export se označí jako nepotvrzený, i když mohl soubor vytvořit. Interní ZIP se zachová pro další pokus. Pokud systémový dialog není dostupný, ZIP zůstane ve vlastním QA profilu. Skript neobchází Android Restricted Settings a nepoužívá RustDesk, ADB, síť, schránku ani vstup do ostatních aplikací.

Úspěšné zpětné čtení ověřuje vybraný dokument, nikoli okamžitou aktualizaci seznamu souborů v připojeném počítači. Zpožděné zobrazení přes MTP samo o sobě neprokazuje selhání exportu.

Ověření exportní opravy: Godot 4.7 na Windows, 18/18 izolovaných kontrol bez spuštění hry. Pokryty jsou úspěšný zápis a hash, nedostupný cíl, prázdný zdroj, zkrácené/chybějící/poškozené zpětné čtení, stavové zprávy, zrušení, zákaz interního cíle, sanitizované záznamy a zachování původního reportu i ZIP. Samostatný parser celého skriptu prošel. Android `content://` poskytovatel, nucený krátký zápis a obnovování MTP nebyly tímto desktopovým testem ověřeny; oprava se tím automaticky nestává součástí dříve vytvořeného APK.

Desktopové spuštění a kontrola balíčku Android nenahrazují spuštění na fyzickém telefonu. Tento skript sám neposkytuje schválení publikace.

## Samostatný výkonnostní režim

Výkonnostní režim vyžaduje **Bazal QA Performance**, původní `startup.tscn` a na Androidu současně feature `device_performance` i cestu vlastního balíčku obsahující `/com.howtogrow.deviceperformance/`. Na desktopu jej zapíná výhradně `BAZAL_QA_MODE=performance`; název aplikace musí také odpovídat a `APPDATA` i skutečný profil musí obsahovat `device-selftest`. Chybějící režim, jiný název či chybějící izolace se odmítnou před spuštěním testu. Původní screenshotový režim nadále používá jméno, feature, balíček a výstupy uvedené výše.

Používá stejný čerstvý herní průchod bez fixture, změny postupu, smazání save nebo zrychlování času. Devět dosažených obrazovek (měření, rostoucí rostlina, sklad, obchod, mapa čajovny, minihra před tahem, minihra po tahu, dílna, návrat do zahrady) dostane přibližně jednu sekundu zahřátí a potom **15 sekund klidného měření**. Navigace, zahřátí a klidné úseky mají samostatné segmenty. Celý běh má limit 300 sekund a skutečné pozastavení aplikace jej přeruší; i nedokončený měřicí úsek se zaznamená.

Během trasy harness nepořizuje PNG, nečte obraz viewportu a nezapisuje průběžné reporty. Zapíše jen úvodní značku; finální JSON a ZIP vzniknou po skončení měření. V klidném úseku je QA overlay skrytý, jeho text se neaktualizuje a neodesílají se syntetické vstupy. Každé okno zaznamenává počítadla těchto činností. Zůstává režie ukládání časů do dvou polí v paměti. Původní hra dál běží včetně svého autosave a animací; její původní startovací cloudový přechod obsahuje vlastní jednorázové čtení obrazu **mimo klidné měřicí úseky**.

Výstupy jsou oddělené:

- `user://performance_audit/report.json`
- `user://performance_audit/bazal-performance-audit.zip` (pouze finální JSON, bez PNG)
- `user://performance_audit/run-started.txt`
- `user://performance_audit/export-receipts.jsonl` při výslovném exportu

JSON schématu 2 obsahuje `performance.segments`, `steady_windows` a `raw_frames`. Každý surový záznam má sloupce `[start_us, end_us, interval_us, segment_id]`; časy jsou monotónní mikrosekundy od vstupu autoloadu. Interval překračující přepnutí segmentu se nezařazuje: první snímek nového segmentu pouze nastaví jeho časovou základnu. Tím lze odlišit přechody od souvislého měření. Statistika zůstává `INFO`, bez tvrzení o 60 FPS, fyzickém komfortu nebo nepřítomnosti pádů bez systémových logů.

Existující profil se stejně jako dříve odmítá bez mazání či přepisování reportu. Oddělená aplikace nečte data původního screenshotového QA balíčku. Ověřený exportní mechanismus s délkou, zpětným čtením a SHA-256 se používá pro oba režimy.

Desktopové ověření režimu (Godot 4.7, 2026-11-01): původní renderovaný průchod dokončen za 177,866 s, 22 kontrol trasy a všech devět měřicích oken splněno. Následná validace 17/17 ověřila čistotu oken, časovou atribuci, nulové PNG/readbacky harnessu, jediný finální report, obsah ZIP a odmítnutí opakování i chybného režimu/izolace. Opětovné otevření zachovalo hashe všech souborů profilu mimo běžné engine logy. Exportní regresní kontroly zůstaly 18/18. Jde o desktopové ověření mechanismu; výkon fyzického Androidu ani skutečné uspání tím potvrzeny nejsou.

## Samostatný renderovací profil

Režim `render` používá **Bazal QA Render**, Android feature `device_render`, balíček `com.howtogrow.devicerender` a vlastní `user://render_audit/`. Na desktopu jej vyžaduje `BAZAL_QA_MODE=render` spolu s odpovídajícím názvem aplikace a oběma izolačními cestami obsahujícími `device-selftest`. Report je `report.json`, archiv `bazal-render-audit.zip`. Screenshotový i původní výkonnostní režim mají nadále své původní identity, výstupy a chování.

Používá stejný původní čerstvý průchod, devět nativních oken po 15 sekundách a limit 300 sekund. Renderovací warmup kromě jedné sekundy vyžaduje alespoň tři vykreslené snímky. Neprovádí PNG ani čtení obrazu a report zapisuje až po měření. Přibývá režie dotazů na renderovací server, takže nejde o neinstrumentované měření.

Schéma 3 obsahuje `render_telemetry`:

- `samples` a `columns`: pro každý vzorek odkaz na surový časový interval, čas začátku/konce dotazů, pozorovaný segment, čítače enginu, varianta rozlišení, bufferovaný CPU/GPU čas kořenového viewportu v ms, samostatný globální CPU čas přípravy renderu a počty canvas draw calls/objektů/primitiv.
- `capabilities` a `metric_observations`: dostupnost API, renderer/driver, pozitivní/nulové/chybějící vzorky a stav podpory. Samotné nuly nikdy nepotvrzují nulovou práci.
- `engine_monitor_samples`: nejvýše jedno čtení za sekundu, termín počítaný až od dokončení předchozího pollu. `TIME_PROCESS` a `TIME_PHYSICS_PROCESS` jsou označeny jako periodicky publikovaná maxima, nikoli přesný CPU čas konkrétního snímku. Čas jejich skutečné publikace není dostupný; shodné hodnoty mohou být staré i legitimně stabilní. `get_monitor_modification_time` je uveden pouze jako údaj o změně registru vlastních monitorů.

Godot 4.7 GLES vrací bufferované viewportové časy (přibližně o dva snímky starší), zatímco globální příprava a canvas počty mohou odpovídat novějšímu renderu. Report je proto nesčítá jako CPU práci jediného přesně přiřazeného snímku. Nativní Android GLES v této implementaci nezachytává GPU timestamps: tam je GPU čas `null` a stav explicitně `unsupported_native_android_gles_4_7`. API se ověřovalo na místním Godotu 4.7; podrobnosti vycházejí z [RenderingServer](https://docs.godotengine.org/en/stable/classes/class_renderingserver.html), [GLES timestamp implementace 4.7](https://github.com/godotengine/godot/blob/4.7-stable/drivers/gles3/storage/utilities.cpp) a [implementace monitorů](https://github.com/godotengine/godot/blob/4.7-stable/main/performance.cpp).

Časování se zapíná pouze pro RID vlastního kořenového viewportu. Godot 4.7 neposkytuje veřejný getter předchozího přepínače; po skončení či přerušení se proto vypíná pouze měření zapnuté tímto testem. Nastavení ovladače se nemění.

### Dočasné porovnání rozlišení

Po měření, skladu a obchodu se může přidat druhé 15sekundové okno s `Window.CONTENT_SCALE_MODE_VIEWPORT`. Přepíná se pouze tento runtime režim. Velikost okna, logická velikost obsahu, faktor ani aspect se nepřenastavují a nic se neukládá do konfigurace. Před intervalem se zobrazí stručná zpráva o dočasně nižší ostrosti, během něj je overlay skrytý.

Porovnání vyžaduje původní CanvasItems, EXPAND a faktor 1. Po zahřátí musí zůstat shodný viditelný logický obdélník, celý herní Control, safe area, aktivní panel, viditelné scroll oblasti včetně pozice a navigační řádek. Při změně geometrie, nepodporovaném režimu či nezmenšení rasteru se původní režim obnoví a porovnání dostane `SKIPPED`. Po každém dokončeném porovnání se obnova znovu ověří před navigací; při přerušení se vlastní změna režimu také vrací.

`resolution_comparisons` obsahuje stav před změnou, po ní a po obnově včetně skutečné velikosti okna, logických obdélníků a `texture_reported_size`. Poslední údaj **není přesný počet rasterových pixelů**: Godot 4.7 `ViewportTexture.get_size()` může u CanvasItems znovu aplikovat stretch. Pole `expected_raster_size_source_derived` je proto výslovně odvozené z logiky Window pro EXPAND/faktor 1, nikoli z readbacku. Na běžném desktopovém okně 432×960 může porovnání správně skončit `SKIPPED`, protože raster již není větší než logický obsah. Izolovaný desktopový test může použít větší počáteční okno; report vždy zaznamenává skutečně získané hodnoty.

Při třech dostupných porovnáních má trasa 12 oken po 15 sekundách. Změna intervalů po snížení rasteru je diagnostický signál, nikoli GPU čas, důkaz CPU/GPU příčiny nebo akceptace výkonu. Bez samostatných systémových logů report také netvrdí nepřítomnost pádů.

Finální desktopové ověření renderovacího režimu (Godot 4.7, 2026-11-01, skript SHA-256 `8d9999d434bacc903aea1f407f186570736f98b597e09a9c70acc9955ec37907`): trasa `PASSED` za 238,927 s, 25 kontrol a 12 oken, 29 556 přiřazených intervalů i renderovacích řádků, 236 čtení periodických monitorů. Validace 27/27 ověřila také skutečný odstup pollů od dokončení předchozího čtení, nulové snímání/zápisy během oken, geometrii vnitřních panelů/scrollů/navigace, obnovu režimu, jediný finální JSON v ZIP a zachování profilu při opakovaném otevření. Samostatných 14/14 kontrol přesných pomocných funkcí ověřilo nedostupnou GPU podporu, nulové/neplatné údaje a odmítání změny geometrie.

Desktopové okno požadované jako 864×1920 operační systém omezil na **864×1041**. Všechny tři skutečně provedené dvojice proto zaznamenaly zdrojově odvozený raster **864×1041 → 796×960**, s totožnou logickou geometrií a návratem původního režimu. Nešlo o plné dvojnásobné zmenšení. První vývojový běh byl úmyslně zastaven před závěrečnou revizí; není dokladem dokončení. Výše uvedený výsledek patří novému izolovanému profilu a přesnému finálnímu hashi. Výsledek telefonu ani Android GPU časování tím potvrzeny nejsou.
