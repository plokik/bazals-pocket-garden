# Jednotný vzhled hry podle skleníku

Platné zadání uživatele z 3. 11. 2026: celá hra má vycházet ze současného
skleníku. Rostliny a sklad jsou součástí stejného výchozího směru. Čajovna,
dílna, měření a budoucí obsah nemají vytvářet vlastní grafický styl.

Toto rozhodnutí má přednost před staršími obecnými paletami a historickými
návrhy v `HOW_TO_GROW_STYLE_BIBLE.md` a `REDESIGN_ROADMAP.md`. Historická
schválení zůstávají dokladem dřívějších variant, nikoli oprávněním vracet
odlišné styly. Konkrétní nové náhledy nadále podléhají osobnímu schválení.

## Zdroj vzhledu

- Skleník: `scripts/ui/greenhouse_preview_view.gd`.
- Malované panely, tlačítka a ikony:
  `scripts/ui/plant_detail_painted_assets.gd` a
  `assets/ui/detail_painted_v2/runtime/`.
- Prostředí: `assets/ui/greenhouse/greenhouse_interior_phase130_two_boxes_v1.png`.
- Barvy skutečných ovládacích prvků: `scripts/ui/sage_ui_palette.gd` a jeho
  shader; přírodní dřevo a ilustrace zachovávají vlastní barvy.
- Písmo: Poppins ExtraBold pro nadpisy a důležité hodnoty, Poppins SemiBold pro
  doplňky. Stejná pravidla pro češtinu a angličtinu při stejné velikosti displeje.

## Pravidla pro všechny obrazovky

1. Používat malované dřevěné rámy, světlé krémové plochy a jemnou zelenou pro
   akce. Zachovat kreslenou tmavou konturu, jasný tvar a decentní lesk z
   existujících textur. Samotné obarvení plochého panelu není shoda stylu.
2. Nové ilustrace mají mít stejnou čitelnost, míru stylizace, obrys a teplé
   denní světlo jako skleník. Nepřidávat realistické či přehnaně zdobené sady.
3. Před novým assetem hledat existující významově správnou ikonu. Pokud chybí,
   připravit nový asset se skleníkovou referencí, nikoli nahrazovat význam
   nejbližším náhodným obrázkem.
   Čajovna a dílna mají vlastní tematickou sadu (mapa, hmoždíř, čaj,
   receptář, bylinky); kresba, kontury, lesk a rámy této sady vycházejí ze
   skleníku. Jejich záhlaví tvoří stejné samostatné cedulky a ovládací prvky,
   ne jiný velký společný panel. Upřesnění uživatele: 3. 11. 2026.
4. Hodnoty a text mají neprůhledný čitelný podklad. Obrázek místnosti se nesmí
   opakovat pod průsvitnými kartami. Rámy nezasahují do textu, ikon ani hitboxů.
5. Zachovat původní malbu rostlin, proporce kocoura, účel dekorací, herní
   pravidla, ovládání a uložení. Sjednocení vzhledu samo o sobě neznamená nové
   rozložení, pravidla nebo přebarvení celých ilustrací.
6. Odlišný jazyk nemění zvolený výtvarný styl ani záměrně celé rozložení.
   Délku textů řešit čitelnou sazbou a bezpečnými vnitřními okraji.
7. Ověřovat nativní snímky běžného, menšího a širšího displeje. Oddělit
   funkční ověření, osobní vizuální schválení, nasazení a fyzický test.
8. Schválené regresní reference se nepřepisují bez výslovného schválení.

## Aktuální sjednocující návrh

Navazující zadání uživatele pro třetí kontrolní variantu:

- Recepty se otevírají klepnutím přímo na namalovaný hmoždíř. Jeho místo
  připomíná jen občasný jemný lesk; přes zásuvky nepatří plovoucí tlačítko.
- Kolo má malou ikonu s odpočtem v horním společném místě čajovny a dílny.
  Samostatná karta RESET nepatří do okna místnosti.
- Mapa má klidnější kresbu, kulaté dřevěné značky a detail po klepnutí na
  úroveň. Velkou trvalou spodní kartu nahradí detail; úkoly a odměny jsou
  dostupné v deníku. Všech deset úrovní musí být dosažitelných i na malém
  displeji, první otevření musí ukázat celý aktuální cíl.
- Upřesnění pro V4: samotná mapa vyplňuje celou obrazovku až do fyzických
  okrajů. Nevkládat ji do velkého obvodového rámu ani do malby jiné
  místnosti. Ovládání plave nad mapou a respektuje bezpečné okraje.
- Upřesnění pro V5: ikonu kola od pozadí odděluje viditelná zlatá aura.
  Pohyb je pomalý a respektuje pauzu i omezený pohyb; odpočet zůstává čitelný.

Přehled a skutečné snímky samostatné kontrolní verze jsou v
`docs/visual-proposals/20261104-wheel-golden-aura-v5/README.md`.
Do osobního schválení se tato varianta nepoužívá v hlavní hře.
