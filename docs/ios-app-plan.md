# iPhone, iPad and Apple Watch app: plan

Status: proposal, not started. Nothing here is built yet.

## Goal

A native companion app for people who row with an iPhone or iPad on the
rower and an Apple Watch on their wrist. It is not going to the App Store:
anyone who wants it builds it from this repo with their own Apple developer
account.

What it adds over the web dashboard:

1. **Apple Watch as the heart-rate source.** The Watch does not broadcast
   heart rate over Bluetooth the way the TICKR does, so the Pi cannot read
   it. The Watch app runs a workout, sends HR to the iPhone, and the iPhone
   forwards it to the Pi. From there it flows through the normal path:
   merger, recorder, FIT file, Strava, HTTP export. The chest strap becomes
   optional.
2. **Apple Health and Activity rings.** The Watch records an indoor rowing
   workout with real HR. At the end, BuoyCast's distance and calories are
   added to it.
3. **Reliable keep-awake and zero setup.** The app keeps the screen on with
   `isIdleTimerDisabled` and finds the Pi over Bonjour, with no URL to type.
4. **Later, optionally:** a Live Activity on the Lock Screen and Dynamic
   Island, and native SwiftUI versions of individual screens.

## Approach: a native shell around the existing dashboard

The iPhone/iPad app is a SwiftUI app whose main view is a `WKWebView`
showing the dashboard the Pi already serves. Native code handles only what
the web can't: discovery, keep-awake, the Watch link, HealthKit.

Why not rewrite the UI in SwiftUI:
- The dashboard already works on iPhone and iPad and gets fixed in one
  place. A full rewrite means every feature ships twice and `types.ts`
  gets a Swift twin to keep in sync.
- The things a native app is good at here are all below the UI.

The shell does not have to stay a shell. Any one screen can later be
rebuilt in SwiftUI and shown instead of the web view while the rest stays
web (see "Phase 5").

## How the pieces talk

```
Apple Watch                 iPhone / iPad app                 Pi (BuoyCast)
───────────                 ─────────────────                 ─────────────
HKWorkoutSession  ──HR──▶   mirrored session   ──WS /ws/hr──▶ HR ingest ──▶ event bus
(indoor rowing)   ◀─────    (watchOS mirroring)               (METRICS_UPDATE, HR only)
                            WKWebView  ◀──── HTTP + WS /ws/live ────  dashboard + live data
                            native WS client ◀── WS /ws/live ──  workout state for keep-awake,
                                                                 Watch start/stop, Health totals
```

- **Watch → iPhone:** watchOS workout mirroring
  (`HKWorkoutSession.startMirroringToCompanionDevice()` and
  `sendToRemoteWorkoutSession(data:)`). It is built for exactly this, and
  iOS launches the iPhone app in the background to receive it.
- **iPhone → Pi:** a new WebSocket, `/ws/hr`. The Pi turns each sample
  into an HR-only `RowingMetrics` on `METRICS_UPDATE`, the same shape the
  TICKR reader publishes, so the merger, the 3-second staleness rule and
  everything downstream work unchanged.
- **Pi → iPhone:** the app opens its own `/ws/live` connection (separate
  from the web view's) to follow workout state.

## Phases

### Phase 0: Pi groundwork (Python, testable without Apple hardware)

- **Bonjour advert.** Add an Avahi service file advertising
  `_buoycast._tcp` on the server port, installed by `deploy/install.sh`.
  The app browses for it with `NWBrowser`.
- **HR ingest.** `WS /ws/hr` accepts JSON messages validated by a new
  Pydantic model (`HeartRateSample`: `bpm`, optional `rr_intervals_ms`,
  `source`), and publishes them like the TICKR reader does. Bad messages
  are rejected at the boundary, not dropped silently.
  - The cross-site guard already allows clients that send no `Origin`
    header (native apps), and rejects browser pages from other sites.
    Add tests for `/ws/hr` with and without `Origin`.
- **Choosing between HR sources.** If the TICKR and the Watch are both
  sending: prefer one (configurable, default TICKR because it reads more
  steadily during rowing) and fall back to the other when the preferred one
  goes stale. `/api/status` gains `hr_source`; the dashboard's heart badge
  shows "Watch" or "TICKR".
- **Docs:** add the `/ws/hr` contract to `docs/architecture-plan.md`.

### Phase 1: iPhone/iPad shell

- `ios/` directory with an **XcodeGen** `project.yml` instead of a
  committed `.xcodeproj`, so the project file doesn't churn in diffs and
  people building it set their team and bundle ID in one local
  `Local.xcconfig` (git-ignored, with a `.example`).
- Targets: iOS 18+ app (iPhone and iPad), watchOS 11+ app.
- On first launch: browse for `_buoycast._tcp`; manual host entry as a
  fallback. Remember the Pi.
- `WKWebView` full screen on the dashboard, with pull-to-reload and a
  native "can't reach BuoyCast" screen.
- Keep the screen on (`UIApplication.shared.isIdleTimerDisabled`) while
  the workout is ACTIVE or PAUSED, driven by the native `/ws/live`
  connection.
- `Info.plist`: `NSAllowsLocalNetworking` (plain HTTP to the Pi),
  `NSLocalNetworkUsageDescription`, `NSBonjourServices`.
- `ios/README.md`: how to build and install from Xcode, and that apps
  installed this way need reinstalling once a year (paid account).

### Phase 2: Apple Watch heart rate

- Watch app with one screen: HR, elapsed time, and a status line
  ("Sending to BuoyCast").
- When a workout starts on the Pi, the iPhone calls
  `HKHealthStore.startWatchApp(with:)` with an indoor rowing configuration,
  so the Watch workout starts without touching the Watch. It can also be
  started from the Watch.
- The Watch runs `HKWorkoutSession` + `HKLiveWorkoutBuilder`
  (`.rowing`, `.indoor`), mirrors to the iPhone, and sends HR about once a
  second. The iPhone forwards it to `/ws/hr`.
- Pause, resume and end follow the Pi's workout state.

### Phase 3: Apple Health finish

- When the Pi ends the workout, the iPhone sends the final distance and
  calories to the Watch, which adds them to the builder and saves the
  workout. Use rowing distance if the SDK has a rowing-specific distance
  type (check for `distanceRowing` in iOS 18 / watchOS 11); otherwise save
  the workout without distance.
- Decide how to avoid **duplicate workouts**: BuoyCast already uploads to
  Strava and exports over HTTP, and Apple Health may also sync to Strava
  or other apps. See open questions.

### Phase 4 (optional): Live Activity

- Pace, HR and time on the Lock Screen and in the Dynamic Island.
- Risk: without a push server, a Live Activity only updates while the app
  is running. During a Watch workout the mirrored session should keep the
  iPhone app alive; without the Watch it may stop updating once the phone
  locks. Prototype before committing to it.

### Phase 5 (optional): native screens

Rebuild individual screens in SwiftUI only where native clearly wins. The
live workout screen is the likely candidate: SwiftUI Charts, haptics on
splits, smoother animation. Settings, history and Strava setup would stay
web.

## Open questions

1. **HR source preference** when both TICKR and Watch are connected:
   default TICKR, or Watch?
2. **Duplicates:** if Apple Health syncs to Strava (or your Training
   database imports Apple Health), the same row could appear twice. Options:
   skip saving to Health, save to Health but turn off BuoyCast's Strava
   upload, or rely on downstream de-duplication.
3. **Minimum versions:** iOS 18 / watchOS 11 is assumed. OK?
4. **iPad:** should the iPad also work as the Watch relay, or only the
   iPhone? (Watch mirroring only reaches the paired iPhone.)

## Testing

- Phase 0 is all Python: unit tests for the ingest model, guard tests for
  `/ws/hr`, merger tests for source selection, run with `--simulate`.
- The `--simulate` backend plus the iOS Simulator cover Phase 1.
- Phases 2–3 need a real Watch: Watch HR does not work in the Simulator.
  Keep the Watch↔iPhone and iPhone↔Pi code behind small protocols so the
  forwarding logic can be unit-tested with fakes.
