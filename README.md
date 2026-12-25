# Roadtrip Guide

An iOS app that narrates the drive: *"Coming up on your right, in about a quarter mile: the Old North Bridge. On April 19, 1775…"*

It uses GPS position, speed and course to work out what you're about to pass and which side it's on. It then speaks a story picked for the youngest listener's age and for the themes the family cares about.

## Run it

You need a Mac with Xcode 16 or later. The app needs iOS 18.

```bash
brew install xcodegen
```

```bash
xcodegen
```

```bash
open RoadtripGuide.xcodeproj
```

To run on an iPhone, sign in to Xcode with your Apple ID (Settings › Accounts), then:

```bash
tools/setup_signing.sh
```

It finds your Team ID, asks for an app ID prefix (such as `com.yourname`), saves both in `Config/Local.xcconfig` (not in git) and runs `xcodegen`. Re-running `xcodegen` later keeps them. The simulator needs none of this.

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
| One voice | `server/voice_server.py`, `VoiceService.swift` | Stories without a recording (Wikipedia places, towns) are made by the voice server in the same Kokoro voice. The app asks for the next few places' audio about 6 minutes ahead, keeps it on the phone, and if a story comes up before its audio is ready, waits up to 5 seconds. With no server, or offline and not cached, the phone's voice reads it. See **Voice server** below. |
| Names | `Resources/pronunciations.json`, `Pronunciations.swift` | How to say names the voices get wrong (Schuylkill → "Skookill", Udvar-Hazy, Pepe's, Concord…). Used for recordings, generated audio and the phone voice, never for text on screen. Editable in Preferences › Voice › Pronunciations; re-run `render_audio.py` after changing the bundled list. |
| Direction of travel | `POI.directions`, `POI.resolved(forCourse:)` | A stop can carry wording (and a trigger point) for one direction. The I-95 state lines welcome you to the state you're entering: southbound, "Pennsylvania" becomes "Delaware", "Delaware" becomes "Maryland" and "Connecticut" becomes "New York". Each direction is its own story, so the drive home isn't blocked by the way out. |
| Offline | `POIRepository`, `VoiceService` | All 56 stops and their audio ship with the app. Wikipedia places found on a trip, and their generated audio, stay on the phone until New trip. |
| Bluetooth | `Narrator` | Over Bluetooth, CarPlay or AirPlay, half a second of silence plays first, so the car's audio is awake before the first word. |
| Driving screen | `DriveView.swift`, `TripModel.screen` | One state at a time: **Ready**, **Between stories** (map, "Next: X, in about 6 min", speed), **Story** (side arrow with words, title on a highway sign at 40 pt or more, progress), **Full detail**, **Quiet**, **Weak GPS** and **Trip ended**. While moving (over 5 mph) it shows only a direction, a title and one status line, with four 76 pt controls: Replay, Skip, Quiet (30 min) and What's around here? There are no pop-ups, and the navigation bar is hidden. Changes are one 300 ms fade, none with Reduce Motion. In landscape the story is on the left, the map in the middle and the controls on the passenger edge. Larger text drops the map, never the title. Every text color is 7:1 contrast or better (`Theme.swift`). |
| Moving or parked | `MotionTracker` | Parked means stopped for 60 s, so a red light never opens the detail. Parked shows the whole story: photo and credit, full text, Read more, Save, Open in Maps, and Wikipedia's license. **I'm a passenger: show more** opens it for one story while moving. Parked for 2 hours ends the trip. |
| Weak GPS | `TripModel.isSignalWeak` | No fix for over 10 s while moving: one status line, and no left or right anywhere, including the lock screen. Offline only drops Wikipedia places: the status line says so. |
| Light and dark | system | Follows the phone's own setting (Settings › Display & Brightness, including Automatic). |
| Curves | `TriggerEngine.curvature`, `alongCurve` | The last 6 seconds of GPS course give the curve the car is on. On a bend (radius 150 m–5 km), "how far ahead" and left or right are measured along that curve for up to a quarter turn, instead of a straight line. Junction turns, wobble and slow driving count as straight. |
| Up next | `TriggerEngine.upcomingList` | Looks 5 minutes ahead, for the card and for preparing audio. Further out, a straight-line guess is usually wrong. |
| Cities | `LookupPlanner`, `TriggerConfig.wikipediaReachCap` | Wikipedia returns at most the 20 nearest articles. Each lookup records how much ground they really covered (10 km out in the country, a few blocks downtown), and the next lookup comes when the car's look-ahead point, 2 minutes ahead, has used up 60% of it, but never within 10 s of the last. In dense areas, Wikipedia places count only within 300 m of the road. |
| Can you see it? | `ContentClassifier.sightline` | Wikipedia doesn't say what's visible, so each place's reach follows what it is: creeks only when you cross them (80 m), rivers 150 m, lakes and bays 400 m, buildings and sites 200 m, towers, lighthouses and bridges 1.5 km, mountains 4 km. Boats, paintings and other things that move or live indoors are never told. |
| Photo and arrow | `PlacePhoto`, `TripModel.liveBearing` | During a story, the place's Wikipedia photo sits at the top of the card (portrait only), and the badge arrow points at the place as you drive, not just at the side it started on. |
| What's around here? | `TriggerEngine.onDemand` | Plays the best nearby story right away, ignoring the wait between stories and reaching 2 km off the road and 3 minutes ahead. |
| Wording | `Wording`, `NarrationComposer` | Kids, Grown-ups, or **Mixed**: the kids' hook, then one grown-up fact (recorded as `<id>.m.body`). The youngest listener still decides which stories play. |
| Lock screen and CarPlay | `RoadtripGuideWidget/`, `LiveActivityController` | A Live Activity shows the story and side, or the next place, on the lock screen and Dynamic Island. Its small layout is what Apple Watch and the CarPlay dashboard (iOS 26) show. |
| Siri | `Intents.swift` | "Replay that in Roadtrip Guide", "Roadtrip Guide skip", "Quiet Roadtrip Guide", "Ask Roadtrip Guide what's around here". |
| Saved places and recap | `TripModel.saved`, `TripRecap` | Save a place from the detail or the trip log; it stays across trips with Open in Maps. End trip shows stories, miles and saved places, with a Share button. |
| App | `RoadtripGuide/` | SwiftUI (iOS 18, `@Observable`). First-time setup asks only who's in the car and which themes; location is explained in one sentence before iOS asks, and if it's refused the Ready screen says what stops working, with a Settings link. |

## Voice server

Wikipedia stories are made in the same voice as the recorded stops by a small server (`server/`). It runs Kokoro, a free open voice model, on its own CPU: no API key, no per-character cost. A 10-second story takes about 2.5 seconds on 4 cores, and every story is cached, so it's only made once.

**On your Mac, for testing at home** (no Docker needed; the first run downloads the 340 MB voice model):

```bash
brew install ffmpeg python@3.12
```

```bash
server/run_on_mac.sh
```

It prints the address and a token to enter in the app (Preferences › Voice), keeps the Mac awake while it runs, and the iPhone must be on the same Wi-Fi. Allow the **Local Network** prompt on the phone, and the incoming-connection prompt on the Mac if one appears.

**With Docker**, anywhere:

```bash
docker build -t roadtrip-voice server
```

```bash
docker run -p 8080:8080 -e ROADTRIP_VOICE_TOKEN=pick-a-long-random-string roadtrip-voice
```

Then in the app, open Preferences › Voice, enter the server's address and the token, and tap **Test voice server**. To try it at home, run it on your Mac and use `http://<your Mac's IP>:8080` while the phone is on the same Wi-Fi. On the road, the server needs a public `https://` address: any host that runs a Docker container works (1 GB memory is enough). The token is optional, but without one anyone who finds the address can use your server; requests are also rate-limited and capped at 1,500 characters. The token is stored in the iPhone Keychain, never in the app's code.

To build an address into the app instead of typing it, set `RoadtripVoiceServer` in `project.yml`.

## Roadmap ideas

- **Tell me more** (parking lot): a button, and a Siri phrase, for more interesting facts about the place just told, from the rest of its Wikipedia article or the stop's extra notes.
- **LLM narration**: rewrite Wikipedia text for the listener's age, tie stops together into a story, and answer *"tell me more"*. Route this through a small backend so no API key ships in the app.
- **More sources**: Wikidata (dates and "instance of" for better themes and years), the National Park Service API, and state historical-marker databases (check their licenses).
- **CarPlay app**: a full audio app with Now Playing controls (the Live Activity already shows on the dashboard).
- **Kid mode extras**: "I spy" prompts, trivia questions with the answer a minute later, and a passport of places you've passed.
- **Voices**: Personal Voice or premium voices, and a mute schedule.

## Web version (no Xcode needed)

`docs/` is a phone web app for iPhone Safari, served by GitHub Pages: a night-drive cockpit (speedometer, heading tape, trip stats), a live dark map with upcoming stops, and story cards with photos from Wikipedia. It uses the same trigger rules, age and theme filters, and Wikipedia source as the iOS app, and **Test drive** simulates I-95 from Baltimore to Delaware.

- **Natural voice:** hand-written stories play pre-recorded neural narration from `docs/audio/` (rendered with the open Kokoro model, voice `af_heart`). Wikipedia stories use the best voice installed on the phone.
- **Rebuild after editing stories:** run `python3 tools/render_audio.py --models <folder with the Kokoro model files>`, then `python3 tools/build_web.py`, which copies `curated_pois.json` into `docs/data/` and flags which stories have audio.
- **Keep the screen on:** Safari only talks while the page is open and the screen is on, so the page keeps the screen awake during a trip.
