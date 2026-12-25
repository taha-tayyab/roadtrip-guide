#!/usr/bin/env python3
"""Record the natural-voice narration for the hand-written stops into docs/audio.

Both apps play these clips: the iPhone app bundles the folder, the web app streams it.
docs/audio/manifest.json remembers what each clip says, so after editing a story only the
clips whose words changed are recorded again. Clips no longer needed are deleted.
docs/audio/timings.json holds each clip's length and where its sentences start: the apps use
the length to start a story early enough, and the sentence starts to resume after an interruption.

Needs Kokoro (pip install kokoro-onnx soundfile) and ffmpeg, plus the model files
kokoro-v1.0.onnx and voices-v1.0.bin from github.com/thewh1teagle/kokoro-onnx releases.

    python3 tools/render_audio.py --models /path/to/model/folder [--voice af_heart] [--dry-run]

The introductions here must match NarrationComposer.swift and compose() in docs/index.html.
"""
import argparse, json, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs/audio")
SOURCE = os.path.join(ROOT, "RoadtripGuide/Resources/curated_pois.json")


def first_sentence(t):
    for m in re.finditer(r"[.!?](\s|$)", t):
        s = t[:m.end()].strip()
        last = s[:-1].split(" ")[-1]
        if not (s.endswith(".") and len(last) <= 3 and last[:1].isupper()) and len(s) >= 20:
            return s
    return t


def intros(p, kid):
    """Recorded introductions by variant. They leave out the distance ("in about half a mile")."""
    n, k = p["name"], p["kind"]
    if k == "town":
        return {"x": f"We're coming into {n}!" if kid else f"Coming up: {n}."}
    if k == "crossing":
        return {"x": f"Here comes {n}!" if kid else f"Coming up: {n}."}
    vis = p.get("visible", "no")
    # Kids' hooks vary by place, as NarrationComposer.hookIndex does. No "Guess what?".
    h = sum(p["id"].split("~")[0].encode("utf-8")) % 3
    look = lambda s: [f"Look out the {s} window! That's {n}.", f"Quick, look {s}! That's {n}.",
                      f"Eyes to the {s}! There's {n}."][h]
    look_ahead = [f"Look straight ahead! We're heading toward {n}.",
                  f"Look out the front window! That's {n} ahead.", f"Eyes straight ahead! There's {n}."][h]
    nearby = lambda s: [f"Did you know? Nearby, off to the {s}, is {n}.",
                        f"Here's something cool. Not far off to the {s} is {n}.",
                        f"Fun fact time! Close by, off to the {s}, is {n}."][h]
    nearby_ahead = [f"Did you know? Somewhere up ahead is {n}.", f"Here's something cool. Not far ahead is {n}.",
                    f"Fun fact time! Somewhere up ahead is {n}."][h]
    v = {}
    if vis in ("yes", "seasonal"):
        for side in ("left", "right"):
            v[side] = look(side) if kid else f"Coming up on your {side}: {n}."
        v["ahead"] = look_ahead if kid else f"Straight ahead: {n}."
    if vis in ("no", "seasonal"):
        for side in ("left", "right"):
            v[f"near-{side}"] = nearby(side) if kid else f"Nearby, off to your {side}: {n}."
        v["near-ahead"] = nearby_ahead if kid else f"Nearby, up ahead: {n}."
    v["around"] = f"Right around here is {n}." if kid else f"You're near {n}."
    return v


PRONUNCIATIONS = os.path.join(ROOT, "RoadtripGuide/Resources/pronunciations.json")


def stops():
    """Every stop as told: each one, plus one per direction-specific wording (id "<id>~<label>"),
    mirroring POI.resolved(forCourse:)."""
    for p in json.load(open(SOURCE)):
        yield p
        for d in p.get("directions") or []:
            v = dict(p, id=f"{p['id']}~{d['label']}")
            v.pop("directions")
            for key in ("name", "shortName", "summary", "kidSummary", "coordinate", "reachMeters", "visible", "wikipedia"):
                if key in d:
                    v[key] = d[key]
            if "summary" in d and "kidSummary" not in d:
                v.pop("kidSummary", None)
            if "name" in d and "shortName" not in d:
                v.pop("shortName", None)
            yield v


def say(text, names):
    """Applies the pronunciation list (whole words, longest first), as Pronunciations.apply does."""
    if not names:
        return text
    pattern = "|".join(re.escape(w) for w in sorted(names, key=len, reverse=True))
    return re.sub(r"(?<![^\W_])(?:" + pattern + r")(?![^\W_])", lambda m: names[m.group(0)], text)


def jobs():
    names = json.load(open(PRONUNCIATIONS))
    out = {"greet.a": "Roadtrip Guide is on. I'll point things out as we go.",
           "greet.k": "Road trip guide is ready! Keep your eyes peeled."}
    for p in stops():
        for age, kid in (("a", False), ("k", True)):
            for var, text in intros(p, kid).items():
                out[f"{p['id']}.{age}.{var}"] = text
            out[f"{p['id']}.{age}.body"] = (p.get("kidSummary") or first_sentence(p["summary"])) if kid else p["summary"]
        # Mixed wording: the kids' introduction, then one grown-up fact.
        out[f"{p['id']}.m.body"] = first_sentence(p["summary"])
    return {name: say(text, names) for name, text in out.items()}


def measure(path):
    """Length in seconds, and sentence starts found from pauses of 0.45 s or more."""
    d = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                             capture_output=True, text=True, check=True).stdout)
    log = subprocess.run(["ffmpeg", "-hide_banner", "-i", path, "-af", "silencedetect=noise=-35dB:d=0.45",
                          "-f", "null", "-"], capture_output=True, text=True).stderr
    ends = [float(x) for x in re.findall(r"silence_end: ([0-9.]+)", log)]
    starts = [0.0] + [round(max(0.0, e - 0.05), 2) for e in ends if e < d - 0.5]
    return {"d": round(d, 2), "s": starts}


def update_timings(wanted, redone):
    path = os.path.join(OUT, "timings.json")
    timings = json.load(open(path)) if os.path.exists(path) else {}
    for name in wanted:
        if name not in timings or name in redone:
            timings[name] = measure(os.path.join(OUT, f"{name}.mp3"))
    json.dump({n: timings[n] for n in sorted(timings) if n in wanted}, open(path, "w"), separators=(",", ":"))
    print(f"timings for {len(wanted)} clips")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", help="folder holding kokoro-v1.0.onnx and voices-v1.0.bin")
    ap.add_argument("--voice", default="af_heart")
    ap.add_argument("--dry-run", action="store_true", help="only list what would change")
    args = ap.parse_args()

    manifest_path = os.path.join(OUT, "manifest.json")
    manifest = json.load(open(manifest_path)) if os.path.exists(manifest_path) else {}
    wanted = jobs()
    todo = [n for n, t in wanted.items()
            if manifest.get(n) != t or not os.path.exists(os.path.join(OUT, f"{n}.mp3"))]
    stale = [f for f in os.listdir(OUT) if f.endswith(".mp3") and f[:-4] not in wanted]
    print(f"{len(wanted)} clips: {len(todo)} to record, {len(stale)} to delete")
    if args.dry_run:
        print("(dry run)")
        for n in todo: print("  record", n)
        for f in stale: print("  delete", f)
        return
    for f in stale:
        os.remove(os.path.join(OUT, f))
        manifest.pop(f[:-4], None)
    if todo:
        if not args.models:
            sys.exit("--models is required to record")
        import soundfile as sf
        from kokoro_onnx import Kokoro
        k = Kokoro(os.path.join(args.models, "kokoro-v1.0.onnx"), os.path.join(args.models, "voices-v1.0.bin"))
        wav = os.path.join(tempfile.mkdtemp(), "clip.wav")
        for i, name in enumerate(todo):
            samples, rate = k.create(wanted[name], voice=args.voice, speed=0.95 if ".k." in name else 1.0, lang="en-us")
            sf.write(wav, samples, rate)
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", wav, "-ac", "1", "-b:a", "48k",
                            os.path.join(OUT, f"{name}.mp3")], check=True)
            manifest[name] = wanted[name]
            if i % 25 == 0:
                print(f"  {i + 1}/{len(todo)} {name}", flush=True)
                json.dump(manifest, open(manifest_path, "w"), indent=0, sort_keys=True)
    json.dump({n: manifest[n] for n in sorted(manifest) if n in wanted}, open(manifest_path, "w"),
              indent=0, sort_keys=True, ensure_ascii=False)
    update_timings(wanted, set(todo))
    print("done")


if __name__ == "__main__":
    main()
