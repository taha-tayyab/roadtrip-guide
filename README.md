# Roadtrip Guide

An iOS app that narrates the drive: *"Coming up on your right, in about a quarter mile: the Old North Bridge. On April 19, 1775…"*

It uses GPS position, speed and course to work out what you're about to pass and which side it's on. It then speaks a story picked for the youngest listener's age and for the themes the family cares about.

## Run it

You need a Mac with Xcode 15 or later.

```bash
brew install xcodegen
```

```bash
xcodegen
```

```bash
open RoadtripGuide.xcodeproj
```

Set your Team under Signing & Capabilities, then run on a simulator or an iPhone.

**Test a drive at your desk:** open **Trip log → Recorded drives** and replay a drive at 1×, 4× or 8×. Every real trip is recorded there as a GPX file you can replay or share, and the Lexington→Concord sample route is included. A replay uses its own memory, so it doesn't use up the real trip's stories. In the simulator you can also start a trip and pick **Debug → Simulate Location → LexingtonToConcord**. Set *How often* to **Chatty** to hear more stops.

**Core logic tests** (no simulator needed):

```bash
cd Packages/RoadtripCore && swift test
```

## How it works

```
CLLocationManager ──► VehicleState (position, speed, course, compass)
                          │
POIRepository ────────────┤   curated_pois.json + Wikipedia geosearch for the road ahead
                          ▼
                    TriggerEngine   "will we pass it within ~40 s, and is it within reach of the road?"
                          ▼
                 NarrationComposer  side + distance + age-appropriate script
                          ▼
                       Narrator     recorded clips (docs/audio) or AVSpeechSynthesizer; lowers music; works locked
```

| Piece | Where | Notes |
|---|---|---|
| Geometry | `Packages/RoadtripCore/.../Geo.swift` | Distance, bearing, and along-track/cross-track position relative to the direction of travel, which gives left, right, ahead or behind. |
| Trigger engine | `TriggerEngine.swift` | Triggers on **time to pass** rather than radius. Each story starts **10 s plus 60% of its length** before passing (up to a minute), so the name comes first and the place goes by while it plays; Earlier/Later shift this. Recorded clip lengths come from `docs/audio/timings.json`; phone-voice stories are estimated from their words. The gap between stories runs from the end of the last one. A story that had to wait (navigation prompt, call) is rechecked and dropped if the place has gone by. |
| Direction | `TriggerEngine.direction(for:)` | Left and right come only from a **reliable GPS course** (5 mph or more, course error under 25°). Slower, the last good heading is kept for 10 minutes; never the compass, since a phone in a mount points anywhere. A place within 20° of straight ahead and under 120 m off the line of travel is "ahead". |
| Little kids | `UserPreferences.allows`, `ContentClassifier.isKidApprovedCategory` | For ages 4–7, Wikipedia places play only from an approved list of categories (parks, museums, bridges, rivers…), matched on the article's short description. No description, no story. |
| Audio | `Narrator.swift` | Lowers music while speaking. Navigation prompts and calls interrupt the guide; afterwards it resumes from the start of the interrupted sentence (sentence starts are in `timings.json`), or drops the story if the place has gone by. |
| Measuring | `DriveReplay.swift`, `DriveReplayTests` | Replays a drive in drive time and reports names said before passing, sides right and repeats: the brief's targets. Run it on a recorded drive with `DRIVE_GPX=/path/to/drive.gpx swift test --filter DriveReplayTests/testRecordedDrive`. |
| Age & themes | `UserPreferences.allows`, `NarrationComposer` | Each POI has a `minAge` and an optional `kidSummary`. Kids get the kid script, or failing that the first sentence. Wikipedia content is rated by keyword rules (`ContentClassifier`). |
| Content | `RoadtripGuide/Resources/curated_pois.json` | Hand-written stories with priority, reach, kid scripts and a `visible` mark (`yes`, `no`, or `seasonal` for leaves-down months). Only visible places get "coming up on your left" wording; hidden places and all Wikipedia places are "nearby". Wikipedia provides worldwide coverage. |
| Memory | `TripModel` | Places told stay told for the whole trip, across app restarts and the drive home, until **New trip**. The Quiet button pauses stories for 15, 30 or 60 minutes. |
| Recorded voice | `docs/audio`, `tools/render_audio.py` | Both apps play the same natural-voice clips for hand-written stops. After editing a story, run the script: it re-records only clips whose words changed (tracked in `docs/audio/manifest.json`). |
| App | `RoadtripGuide/` | SwiftUI (iOS 17, `@Observable`): map, current story, replay/skip, trip log, preferences and onboarding. |

## Roadmap ideas

- **LLM narration**: rewrite Wikipedia text for the listener's age, tie stops together into a story, and answer *"tell me more"*. Route this through a small backend so no API key ships in the app.
- **More sources**: Wikidata (dates and "instance of" for better themes and years), the National Park Service API, and state historical-marker databases (check their licenses).
- **Route-aware prefetch**: use the destination from Apple Maps or a route the user picks to download content in advance, so it works offline in dead zones.
- **CarPlay**: an audio app with Now Playing controls.
- **Kid mode extras**: "I spy" prompts, trivia questions with the answer a minute later, and a passport of places you've passed.
- **Voices**: Personal Voice or premium voices, and a mute schedule.

## Web version (no Xcode needed)

`docs/` is a phone web app for iPhone Safari, served by GitHub Pages: a night-drive cockpit (speedometer, heading tape, trip stats), a live dark map with upcoming stops, and story cards with photos from Wikipedia. It uses the same trigger rules, age and theme filters, and Wikipedia source as the iOS app, and **Test drive** simulates I-95 from Baltimore to Delaware.

- **Natural voice:** hand-written stories play pre-recorded neural narration from `docs/audio/` (rendered with the open Kokoro model, voice `af_heart`). Wikipedia stories use the best voice installed on the phone.
- **Rebuild after editing stories:** run `python3 tools/render_audio.py --models <folder with the Kokoro model files>`, then `python3 tools/build_web.py`, which copies `curated_pois.json` into `docs/data/` and flags which stories have audio.
- **Keep the screen on:** Safari only talks while the page is open and the screen is on, so the page keeps the screen awake during a trip.
