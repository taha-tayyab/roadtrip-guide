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

**Test a drive at your desk:** start a trip in the simulator, then pick **Debug → Simulate Location → LexingtonToConcord**. The route follows the Battle Road from Lexington Green to the Old North Bridge, past the curated stops. Set *How often* to **Chatty** to hear more of them.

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
                       Narrator     AVSpeechSynthesizer, ducks music, works with the screen locked
```

| Piece | Where | Notes |
|---|---|---|
| Geometry | `Packages/RoadtripCore/.../Geo.swift` | Distance, bearing, and along-track/cross-track position relative to the direction of travel, which gives left, right, ahead or behind. |
| Trigger engine | `TriggerEngine.swift` | Triggers on **time to pass** rather than radius, so the warning comes earlier on the highway and later in town. Also handles the gap between stories, no repeats, priority and theme scoring, and a plain radius when parked. |
| Direction | `VehicleState.travelDirection` | Uses **GPS course** when moving. A phone in a dash mount points wherever the mount points, so its compass says little about the car. Falls back to the compass when stopped or walking. |
| Age & themes | `UserPreferences.allows`, `NarrationComposer` | Each POI has a `minAge` and an optional `kidSummary`. Kids get the kid script, or failing that the first sentence. Wikipedia content is rated by keyword rules (`ContentClassifier`). |
| Content | `RoadtripGuide/Resources/curated_pois.json` | Hand-written stories with priority, reach and kid scripts. Wikipedia provides worldwide coverage. |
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
- **Rebuild after editing stories:** render any new clips, then run `python3 tools/build_web.py`, which copies `curated_pois.json` into `docs/data/` and flags which stories have audio.
- **Keep the screen on:** Safari only talks while the page is open and the screen is on, so the page keeps the screen awake during a trip.
