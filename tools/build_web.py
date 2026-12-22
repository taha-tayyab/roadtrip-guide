#!/usr/bin/env python3
"""Copy the curated stories into the web app (docs/) and flag the ones that have
recorded narration in docs/audio. Run after editing curated_pois.json or rendering audio."""
import json, os
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = os.path.join(root, "RoadtripGuide/Resources/curated_pois.json")
audio = os.path.join(root, "docs/audio")
pois = json.load(open(src))
for p in pois:
    p["audio"] = all(os.path.exists(f"{audio}/{p['id']}.{age}.body.mp3") for age in "ak")
os.makedirs(os.path.join(root, "docs/data"), exist_ok=True)
json.dump(pois, open(os.path.join(root, "docs/data/curated_pois.json"), "w"), ensure_ascii=False, separators=(",", ":"))
# The web app's phone-voice fallback uses the same pronunciation list.
names = json.load(open(os.path.join(root, "RoadtripGuide/Resources/pronunciations.json")))
json.dump(names, open(os.path.join(root, "docs/data/pronunciations.json"), "w"), ensure_ascii=False, separators=(",", ":"))
print(f"{len(pois)} stories, {sum(p['audio'] for p in pois)} with recorded audio")
