"""Check paired, unmodified gameplay PNGs and prepare a local review gallery."""
from pathlib import Path
import argparse
import hashlib
import html
import json
import shutil
from PIL import Image

parser = argparse.ArgumentParser()
parser.add_argument("--capture-root", type=Path, required=True)
parser.add_argument("--output", type=Path, required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
source = args.capture_root.resolve()
out = args.output.resolve()
ids = ["01-garden", "02-care", "03-greenhouse", "04-map", "05-matching", "06-pouring", "07-workshop", "08-professor"]
names = {
    "cs": ["Zahrada plná bylinek", "Péče o mátu", "Pěstování ve skleníku", "Mapa čajovny", "Spojování bylinek", "Nalévání čaje", "Dílna a kocour", "Profesor Bazal"],
    "en": ["A garden of herbs", "Caring for mint", "Growing in the greenhouse", "Teahouse map", "Connecting herbs", "Pouring tea", "Workshop and cat", "Professor Bazal"],
}
captures = {}
rows = []
for lang in ["cs", "en"]:
    capture = json.loads((source / f"{lang}-final/capture.json").read_text(encoding="utf-8"))
    assert capture["language"] == lang and capture["pixel_size"] == [1080, 1920]
    assert capture["logical_size"] == [432, 768]
    assert capture["minigame_completed_through_input"] is True
    assert [item["id"] for item in capture["screenshots"]] == ids
    captures[lang] = capture
    actual_files = sorted(p.stem for p in (source / f"{lang}-final").glob("*.png"))
    assert actual_files == ids
    for item, title in zip(ids, names[lang]):
        path = source / f"{lang}-final/{item}.png"
        with Image.open(path) as picture:
            assert picture.format == "PNG" and picture.mode == "RGB"
            assert picture.size == (1080, 1920)
            picture.verify()
        assert path.stat().st_size < 8 * 1024 * 1024
        rows.append({"path": f"{lang}/screenshots/{item}.png", "sha256": hashlib.sha256(path.read_bytes()).hexdigest(), "bytes": path.stat().st_size, "size": [1080, 1920], "mode": "RGB", "alt": title})

geometry = []
for cs, en in zip(captures["cs"]["screenshots"], captures["en"]["screenshots"]):
    first = {n["path"]: n["rect"] for n in cs["controls"]}
    second = {n["path"]: n["rect"] for n in en["controls"]}
    assert first.keys() == second.keys(), cs["id"]
    difference = max((abs(x - y) for key in first for x, y in zip(first[key], second[key])), default=0)
    assert difference <= 0.01, (cs["id"], difference)
    geometry.append({"screen": cs["id"], "buttons": len(first), "max_difference_logical_px": difference})

out.mkdir(parents=True, exist_ok=True)
evidence = out / "evidence"
evidence.mkdir(exist_ok=True)
for lang in ["cs", "en"]:
    target = out / lang / "screenshots"
    target.mkdir(parents=True, exist_ok=True)
    for item in ids:
        original = source / f"{lang}-final/{item}.png"
        destination = target / original.name
        if destination.exists() and destination.read_bytes() != original.read_bytes():
            raise ValueError(f"Refusing to replace different reviewed image: {destination}")
        shutil.copyfile(original, destination)
    shutil.copyfile(source / f"{lang}-final/capture.json", evidence / f"capture-{lang}.json")
    shutil.copyfile(source / f"{lang}-final.log", evidence / f"capture-{lang}.log")

tracked_inputs = [root / "project.godot", root / "main.tscn"]
for folder in ["scripts", "data"]:
    tracked_inputs.extend(p for p in (root / folder).rglob("*") if p.suffix in [".gd", ".json"])
report = {"status": "PASSED", "visual_approval": "PENDING", "published": False, "image_checks": len(rows), "language_geometry": geometry,
          "scope": "Production Godot views rendered at 1080x1920 in a GPU SubViewport; isolated prepared profiles. Not physical Android captures or evidence of new-player comprehension. Button geometry checked, visual content reviewed separately.",
          "images": rows, "source_hashes": {p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(tracked_inputs)}}
(evidence / "screenshots.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

sections = []
for lang in ["cs", "en"]:
    cards = "".join(f'<figure><a href="{lang}/screenshots/{item}.png"><img loading="lazy" width="1080" height="1920" src="{lang}/screenshots/{item}.png" alt="{html.escape(title)}"></a><figcaption>{i + 1:02}. {html.escape(title)}</figcaption></figure>' for i, (item, title) in enumerate(zip(ids, names[lang])))
    copy = html.escape((out / lang / "full-description.txt").read_text(encoding="utf-8"))
    sections.append(f'<section id="{lang}" {"hidden" if lang == "en" else ""}><div class="grid">{cards}</div><details><summary>{"Popis hry" if lang == "cs" else "Game description"}</summary><pre>{copy}</pre></details></section>')
page = '''<!doctype html><html lang="cs"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Bazal’s Pocket Garden – podklady k vydání</title>
<style>body{margin:0;background:#eff3df;color:#263b2c;font:16px system-ui}main{max-width:1360px;margin:auto;padding:28px}h1{font-size:28px;margin:0 0 12px}p{max-width:850px;line-height:1.55}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(230px,1fr));gap:22px}figure{margin:0}img{width:100%;height:auto;border-radius:8px;display:block}figcaption{padding:10px 0;font-weight:600}nav{margin:22px 0;display:flex;gap:10px}button{padding:12px 28px;border:2px solid #304d35;border-radius:10px;background:#e8efd6;font:inherit;cursor:pointer}button[aria-pressed=true]{background:#b7cf8c;font-weight:700}details{margin-top:30px}summary{cursor:pointer;font-weight:700}pre{white-space:pre-wrap;font:inherit;line-height:1.65;max-width:800px}[hidden]{display:none}</style>
<main><h1>Bazal’s Pocket Garden</h1><p>Podklady pro Google Play ke schválení · 29. 10. 2026. Osm skutečných herních obrazovek pro každý jazyk, shodně 1080 × 1920. Kliknutím otevřeš původní PNG.</p><p>Pořízeno v aktuální desktopové verzi hry s připraveným testovacím postupem. Nejde o snímky z fyzického telefonu ani o již publikovanou verzi.</p><nav aria-label="Jazyk náhledu"><button id="cs-tab" aria-pressed="true" onclick="choose('cs')">Čeština</button><button id="en-tab" aria-pressed="false" onclick="choose('en')">English</button></nav>'''
page += "".join(sections)
page += '''</main><script>function choose(lang){for(const id of ['cs','en']){document.getElementById(id).hidden=id!==lang;document.getElementById(id+'-tab').setAttribute('aria-pressed',String(id===lang));}}</script></html>'''
(out / "index.html").write_text(page, encoding="utf-8")
print("STORE_IMAGES_PASSED=16 CS_EN_BUTTON_GEOMETRY_PASSED=8")
