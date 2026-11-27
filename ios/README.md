# BuoyCast for iPhone, iPad and Apple Watch

A companion app for the BuoyCast Pi. It finds the Pi by itself, shows the
dashboard full screen, and while you row switches to a native workout
screen (big numbers, a live chart, a buzz at every 500 m). It shows the row
on the Lock Screen and in the Dynamic Island, keeps the screen on, and
sends heart rate from an **Apple Watch** or **AirPods Pro 3** to the rower.
It can also save each row to **Apple Health** (off until you turn it on).

It isn't on the App Store. You build it from this folder with Xcode and your
own Apple developer account.

## What you need

- A Mac with **Xcode 27** or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  (`brew install xcodegen`)
- An **Apple developer account**. A paid account is best: apps installed
  with a free account stop opening after 7 days, a paid one after a year.
- iPhone or iPad on **iOS/iPadOS 27**; Apple Watch on **watchOS 26** or later
- A BuoyCast Pi running a release newer than 0.3.2 (it needs `/ws/hr`)

## Build and install

```bash
cd ios
cp Config/Local.xcconfig.example Config/Local.xcconfig
# edit Config/Local.xcconfig: your Team ID and a bundle ID prefix you own
xcodegen
open BuoyCast.xcodeproj
```

In Xcode, pick your iPhone (or iPad) as the run destination and press Run.
The Watch app installs with it; if it doesn't appear on the Watch, open the
Watch app on the iPhone and install BuoyCast from the list.

`BuoyCast.xcodeproj` is generated from `project.yml` and isn't committed.
Change `project.yml` and run `xcodegen` again.

## Using it

1. Open BuoyCast. It finds the Pi on your Wi-Fi (or type its address).
2. Start rowing. When the Pi starts a workout, the app starts the Watch app
   (or reads AirPods on its own) and the dashboard's heart badge shows where
   the heart rate is coming from.
3. When the workout ends, the Watch workout ends too. It's saved to Apple
   Health only if **Save rows to Apple Health** is on.

While a workout runs, the app shows its own workout screen with Pause and
End. The grid button at the top right switches to the web dashboard, and
the **Workout view** pill switches back. After the row, the dashboard's
completion screen takes over as usual.

App settings (Apple Health, Watch / AirPods, the workout screen, the Lock
Screen live activity, which rower) are under the
dashboard's **Settings → App settings**. Whether Apple heart rate or a TICKR
wins when both are sending is the **Preferred heart rate** setting on the
same page; that one is stored on the Pi.

**iPad:** works the same, with AirPods heart rate. Apple Watch heart rate
only reaches the Watch's paired iPhone, so rowing with an iPad and a Watch
needs that iPhone nearby with BuoyCast open.

## How it fits together

See [docs/ios-app-plan.md](../docs/ios-app-plan.md) for the design and the
`/ws/hr` contract in [docs/architecture-plan.md](../docs/architecture-plan.md).

```
BuoyCast/        iPhone/iPad app: web view, Bonjour, /ws/live + /ws/hr, HealthKit,
                 native workout screen (Workout/)
BuoyCastWidgets/ Live Activity (Lock Screen and Dynamic Island)
BuoyCastWatch/   Watch app: workout session mirrored to the iPhone
Shared/          Message formats and the workout session wrapper (app + Watch)
ActivityShared/  Live Activity data, views, colours and formatting (app + widget)
BuoyCastTests/   Unit tests (no HealthKit or network needed)
```

Run the tests:

```bash
xcodebuild test -project BuoyCast.xcodeproj -scheme BuoyCast \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' CODE_SIGNING_ALLOWED=NO
```

Heart rate can only be tried on real devices; the Simulator has no Watch
or AirPods sensors. With `python -m src.main --simulate` on your Mac and
the app pointed at the Mac's address, everything else works in the Simulator.
