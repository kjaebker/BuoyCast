# iPhone, iPad and Apple Watch app: plan

Status: all phases built (2026-11-26). The Pi side is tested; the app
builds, its unit tests pass, and the screens were checked in the Simulator
against `--simulate`. Not yet tried on real devices: Watch/AirPods heart
rate, Apple Health saving, and the Live Activity on the Lock Screen and in
the Dynamic Island (the Simulator suspends the app in the background
without a HealthKit session).

## Goal

A native companion app for people who row with an iPhone or iPad on the
rower and an Apple Watch on their wrist or AirPods Pro 3 in their ears. It is not going to the App Store:
anyone who wants it builds it from this repo with their own Apple developer
account.

What it adds over the web dashboard:

1. **Apple Watch or AirPods Pro 3 as the heart-rate source.** Neither
   broadcasts heart rate over Bluetooth the way the TICKR does, so the Pi
   cannot read them. The app gets HR from HealthKit and forwards it to the
   Pi. From there it flows through the normal path: merger, recorder, FIT
   file, Strava, HTTP export. The chest strap becomes optional; in
   practice it is the rarely used backup.
   - **Watch:** the Watch app runs a workout and mirrors it to the iPhone.
   - **AirPods Pro 3:** the iPhone or iPad runs the workout session itself
     (`HKWorkoutSession` on iOS/iPadOS, available since 26). Apple says
     AirPods Pro 3 HR works in "supported third-party apps" during
     workouts; confirm with a prototype that a third-party session gets
     live HR samples (Phase 2). AirPods give HR only, no HRV.
2. **Apple Health and Activity rings (opt-in).** If Apple Health is
   turned on in the app's settings, the workout is saved to Health with
   real HR, and BuoyCast's distance is added at the end.
3. **Reliable keep-awake and zero setup.** The app keeps the screen on with
   `isIdleTimerDisabled` and finds the Pi over Bonjour, with no URL to type.
4. **Later, optionally:** a Live Activity on the Lock Screen and Dynamic
   Island, and native SwiftUI versions of individual screens.

## Approach: fully native

Decided 2026-11-26: the app has no web content. Every screen is SwiftUI,
talking to the Pi's REST API and WebSockets directly: home (status, live
numbers, unfinished-workout banner, the "Rowing detected" countdown),
the live workout screen, the completion screen (summary, chart, export
status, Strava upload), workout history with details, and one Settings
screen covering this device, the Pi's settings, Strava, export, software
updates, logs and restarts.

The first version wrapped the web dashboard in a `WKWebView`. It was
dropped because a native app should feel native end to end, and the
screens the app needs most (the workout screen, the Live Activity) were
native already. The web dashboard stays for browsers on any device.

The cost: features land twice, and the Swift models in
`ios/BuoyCast/Pi/PiModels.swift` must follow the Pi's API like
`dashboard/src/types.ts` does. The only page that opens outside the app is
Strava's sign-in, in Safari, because Strava's OAuth redirect goes to the
Pi.

## How the pieces talk

```
Apple Watch                 iPhone / iPad app                 Pi (BuoyCast)
───────────                 ─────────────────                 ─────────────
HKWorkoutSession  ──HR──▶   mirrored session   ──WS /ws/hr──▶ HR ingest ──▶ event bus
(indoor rowing)   ◀─────    (watchOS mirroring)               (METRICS_UPDATE, HR only)
                            — or —
AirPods Pro 3     ──HR──▶   local HKWorkoutSession ──WS /ws/hr──▶ (same)
                            SwiftUI screens ◀── HTTP /api/* ──── workouts, settings, control
                            live client ◀────── WS /ws/live ──── metrics, workout state
```

- **Watch → iPhone:** watchOS workout mirroring
  (`HKWorkoutSession.startMirroringToCompanionDevice()` and
  `sendToRemoteWorkoutSession(data:)`). It is built for exactly this, and
  iOS launches the iPhone app in the background to receive it. Mirroring
  only reaches the Watch's paired iPhone, never an iPad.
- **AirPods → iPhone or iPad:** the app runs its own `HKWorkoutSession`
  and `HKLiveWorkoutBuilder` and reads heart rate from the builder. If both
  the Watch and AirPods are worn, iOS picks the more accurate one itself.
- **iPhone → Pi:** a new WebSocket, `/ws/hr`. The Pi turns each sample
  into an HR-only `RowingMetrics` on `METRICS_UPDATE`, the same shape the
  TICKR reader publishes, so the merger, the staleness rule (5 seconds in `merger.py`) and
  everything downstream work unchanged.
- **Pi → iPhone:** the app's `/ws/live` connection carries live metrics
  and workout state; everything else is the REST API.

## Phases

### Phase 0: Pi groundwork (Python, testable without Apple hardware)

- **Bonjour advert.** Add an Avahi service file advertising
  `_buoycast._tcp` on the server port, installed by `deploy/update.sh` (which `install.sh` runs).
  The app browses for it with `NWBrowser`.
- **HR ingest.** `WS /ws/hr` accepts JSON messages validated by a new
  Pydantic model (`HeartRateSample`: `bpm`, optional `rr_intervals_ms`,
  `source`), and publishes them like the TICKR reader does. Bad messages
  are rejected at the boundary, not dropped silently.
  - The cross-site guard already allows clients that send no `Origin`
    header (native apps), and rejects browser pages from other sites.
    Add tests for `/ws/hr` with and without `Origin`.
- **Choosing between HR sources.** A toggle in Settings picks the
  preferred source: "Apple (Watch / AirPods)" or "TICKR". The default is
  Apple, since that is what's usually worn. The other source is the
  fallback when the preferred one goes stale (5 seconds). Stored on
  the Pi in `app_settings.preferred_hr_source`. `/api/status` gains `hr_source`;
  the dashboard's heart badge shows "Watch", "AirPods" or "TICKR".
- **Docs:** add the `/ws/hr` contract to `docs/architecture-plan.md`.

### Phase 1: iPhone/iPad shell

- `ios/` directory with an **XcodeGen** `project.yml` instead of a
  committed `.xcodeproj`, so the project file doesn't churn in diffs and
  people building it set their team and bundle ID in one local
  `Local.xcconfig` (git-ignored, with a `.example`).
- Targets: iOS/iPadOS 27+ app (iPhone and iPad), watchOS 26+ app.
- On first launch: browse for `_buoycast._tcp`; manual host entry as a
  fallback. Remember the Pi.
- Native screens for everything the web dashboard does (see "Approach").
  At first this was a `WKWebView` on the dashboard; replaced the same day.
- Keep the screen on (`UIApplication.shared.isIdleTimerDisabled`) while
  the workout is ACTIVE or PAUSED, driven by the native `/ws/live`
  connection.
- `Info.plist`: `NSAllowsLocalNetworking` (plain HTTP to the Pi),
  `NSLocalNetworkUsageDescription`, `NSBonjourServices`.
- `ios/README.md`: how to build and install from Xcode, and that apps
  installed this way need reinstalling once a year (paid account).

### Phase 2: Apple Watch and AirPods heart rate

Start with a throwaway prototype: an iPhone `HKWorkoutSession` with
AirPods Pro 3 in, checking that live HR samples arrive about once a
second. That result decides whether AirPods is a supported source or only
a "maybe".

- Watch app with one screen: HR, elapsed time, and a status line
  ("Sending to BuoyCast").
- When a workout starts on the Pi, the iPhone calls
  `HKHealthStore.startWatchApp(with:)` with an indoor rowing configuration,
  so the Watch workout starts without touching the Watch. It can also be
  started from the Watch.
- The Watch runs `HKWorkoutSession` + `HKLiveWorkoutBuilder`
  (`.rowing`, `.indoor`), mirrors to the iPhone, and sends HR about once a
  second. The iPhone forwards it to `/ws/hr`.
- Without a Watch (or on an iPad), the app starts its own indoor rowing
  `HKWorkoutSession` and forwards AirPods HR the same way.
- Pause, resume and end follow the Pi's workout state.

### Phase 3: Apple Health finish (opt-in)

- **Destinations are opt-in, one switch each.** The app's settings get an
  "Save to Apple Health" switch, off until you turn it on (it's what
  asks for HealthKit write permission). Strava is already opt-in: nothing
  uploads until you connect it. HTTP export is on only when a URL is set.
  Use the ones you want; that is the whole duplicate story.
- With Health off, the workout session still runs for HR, but it's
  discarded at the end instead of saved.
- With Health on, when the Pi ends the workout the app adds the final
  distance to the builder (calories come from the Watch/iPhone's own
  heart-rate estimate, so they aren't counted twice) and saves it (on the Watch if the
  Watch ran the session, otherwise on the iPhone/iPad). Use rowing
  distance if the SDK has a rowing-specific distance type (check for
  `distanceRowing`); otherwise save the workout without distance.

### Phase 4 (optional): Live Activity

- Pace, HR and time on the Lock Screen and in the Dynamic Island.
- Risk: without a push server, a Live Activity only updates while the app
  is running. During a Watch workout the mirrored session should keep the
  iPhone app alive; without the Watch it may stop updating once the phone
  locks. Prototype before committing to it.
- **Built:** a WidgetKit extension (`BuoyCastWidgets`) with Lock Screen,
  compact, minimal and expanded Dynamic Island views. The app starts it
  when the Pi starts a workout, updates it at most every 5 seconds (the
  clock ticks on its own with `Text(timerInterval:)`), and on end leaves
  a "Finished" card with time, distance and average pace for 15 minutes.
  A setting turns it off. Both the Watch (mirrored) and AirPods (local)
  paths run an `HKWorkoutSession` on the iPhone, which should keep the app
  running while locked; the TICKR-only case has no such session and may
  freeze until the app is opened.

### Phase 5 (optional): native screens

Rebuild individual screens in SwiftUI only where native clearly wins. The
live workout screen is the likely candidate: SwiftUI Charts, haptics on
splits, smoother animation. Settings, history and Strava setup would stay
web.
- **Built:** the live workout screen (`BuoyCast/Workout/WorkoutScreen.swift`).
  It's shown while the Pi is ACTIVE or PAUSED: big pace,
  time and distance, tiles for stroke rate, power and heart rate (with its
  source), a Swift Charts graph of the last five minutes (heart, stroke or
  power), pause/resume and end (via `POST /api/workout/...`), and a banner
  plus haptic at every 500 m split. iPad portrait is one column with the
  chart and splits sharing the bottom; landscape is two columns. Since the
  app went fully native, the completion screen, history and settings are
  SwiftUI too.

## Decisions (2026-11-26)

1. **HR source:** a Settings toggle between Apple (Watch / AirPods) and
   TICKR, default Apple; the other is the fallback.
2. **Duplicates:** every destination (Apple Health, Strava, HTTP export)
   is its own opt-in switch. No automatic de-duplication.
3. **Minimum versions:** iOS/iPadOS 27, watchOS 26.
4. **iPad:** a full client: all screens, keep-awake, and AirPods HR through
   its own workout session. Watch HR needs the paired iPhone nearby,
   because mirroring can't reach an iPad. The TICKR works with any device,
   since the Pi reads it directly.
5. **No web in the app:** every screen is native; the web dashboard stays
   for browsers.

## Open questions

1. Do third-party iOS workout sessions get live AirPods Pro 3 HR? Settled
   by the Phase 2 prototype.

## Testing

- Phase 0 is all Python: unit tests for the ingest model, guard tests for
  `/ws/hr`, merger tests for source selection, run with `--simulate`.
- The `--simulate` backend plus the iOS Simulator cover Phase 1.
- Phases 2–3 need a real Watch: Watch HR does not work in the Simulator.
  Keep the Watch↔iPhone and iPhone↔Pi code behind small protocols so the
  forwarding logic can be unit-tested with fakes.
