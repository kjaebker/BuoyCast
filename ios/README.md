# BuoyCast for iPhone, iPad and Apple Watch

A fully native companion app for the BuoyCast Pi: everything the web
dashboard does, in SwiftUI. It finds the Pi by itself, offers to start
when you begin rowing, and shows a workout screen built for a glance
between strokes (big numbers, a live chart, a buzz at every 500 m). It
shows the row on the Lock Screen and in the Dynamic Island, keeps the
screen on, and sends heart rate from an **Apple Watch** or **AirPods Pro 3**
to the rower. It can also save each row to **Apple Health** (off until you
turn it on).

It isn't on the App Store. You build it from this folder with Xcode and your
own Apple developer account, then install it over USB. This guide goes
through it step by step.

## What you need

- A Mac with **Xcode 27** or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  (`brew install xcodegen`).
- An **Apple developer account**. A paid account ($99/year) is best: apps
  installed with a free account stop opening after 7 days, a paid one after
  a year. The app has been tested with a paid account.
- An iPhone or iPad on **iOS/iPadOS 27**, and optionally an Apple Watch on
  **watchOS 26** or later, paired with that iPhone.
- A BuoyCast Pi running a release **newer than 0.3.2**. The app needs the
  Pi's `/ws/hr` heart-rate socket and its Bonjour advert, which arrive after
  0.3.2. Until that release is out, install the Pi from this repo; see
  [Updating the Pi from source](#updating-the-pi-from-source).

## 1. Set up signing

Your Team ID and bundle ID live in a file git ignores, so they never end up
in a commit:

```bash
cd ios
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Edit `Config/Local.xcconfig`:

- `BUOYCAST_TEAM`: your 10-character Team ID. Find it on
  [developer.apple.com](https://developer.apple.com/account) under
  **Membership details**, or in Xcode under **Settings → Accounts**.
- `BUNDLE_ID_PREFIX`: a reverse-DNS prefix you own, such as
  `com.yourname`. The app becomes `<prefix>.BuoyCast`, and the Watch app
  and widget get IDs under it.

Sign in to the same account in Xcode (**Settings → Accounts**) so it can
create the signing certificates and profiles for you.

## 2. Generate the Xcode project

```bash
xcodegen
open BuoyCast.xcodeproj
```

`BuoyCast.xcodeproj`, the Info.plists and the entitlements files are
generated from `project.yml` and aren't committed. To change settings, edit
`project.yml` and run `xcodegen` again.

## 3. Install on your iPhone or iPad

1. Plug the iPhone or iPad into the Mac and tap **Trust** on it.
2. Turn on Developer Mode on the iPhone or iPad: **Settings → Privacy &
   Security → Developer Mode**, then restart when asked. The option only
   appears after the device has been connected to Xcode once.
3. In Xcode, pick the device as the run destination (top of the window)
   and press **Run** (⌘R). The first build takes a few minutes.

The Watch app is installed with the iPhone app. If it doesn't appear on the
Watch, open the **Watch** app on the iPhone, scroll to **Available Apps**
and tap **Install** next to BuoyCast.

### If the Watch app won't install

A development build (what **Run** makes) only runs on a Watch that has
Developer Mode on. If the Watch says the app's *integrity could not be
verified* or that it *requires Developer Mode*:

1. Keep the Watch on its charger, unlocked, near the Mac and the iPhone.
   Open Xcode's **Window → Devices and Simulators** and wait until the Watch
   is listed as connected. Then on the Watch: **Settings → Privacy &
   Security → Developer Mode**, and restart it.
2. If the Watch keeps dropping in and out of the Devices window and
   Developer Mode never appears, install an **Ad Hoc** build instead (see
   below). Ad Hoc builds don't need Developer Mode on any device.

### Ad Hoc install (no Developer Mode needed)

Register each device's UDID on
[developer.apple.com](https://developer.apple.com/account/resources/devices/list)
under **Certificates, IDs & Profiles → Devices**: the iPhone or iPad, and
the Watch as a **watchOS** device. Xcode's Devices window shows each UDID
as its *Identifier*.

Create an `ExportOptions.plist` outside the repo (or in `ios/build/`, which
git ignores):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>release-testing</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>YOUR_TEAM_ID</string>
</dict>
</plist>
```

Then build, export and install:

```bash
xcodebuild archive -project BuoyCast.xcodeproj -scheme BuoyCast \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/BuoyCast.xcarchive -allowProvisioningUpdates

xcodebuild -exportArchive -archivePath build/BuoyCast.xcarchive \
  -exportOptionsPlist build/ExportOptions.plist \
  -exportPath build/export -allowProvisioningUpdates

xcrun devicectl list devices      # find your iPhone's identifier
xcrun devicectl device install app --device <identifier> build/export/BuoyCast.ipa
```

An Ad Hoc build runs for a year, until its provisioning profile runs out.
After that, build and install it again.

### Installing a new build

The Watch only replaces its copy of the app when the build number goes up.
Before reinstalling, increase `CURRENT_PROJECT_VERSION` in `project.yml`
and run `xcodegen` again. Otherwise the iPhone updates but the Watch keeps
the old build.

## 4. First launch

1. Open BuoyCast and allow **Local Network** access when asked. That's how
   it finds the Pi; if you said no, turn it back on under **Settings →
   Privacy & Security → Local Network**.
2. The app lists the BuoyCast Pis on your Wi-Fi. Tap yours. If none shows
   up, type its address instead, such as `buoycast.local` or
   `192.168.1.40:8080`.
3. For Watch or AirPods heart rate, turn on **Send Apple heart rate**
   under **Settings → This device** and allow Health access when asked.
   Saving rows to Apple Health is a separate switch, under **Apple
   Health**.

## Using it

1. Start rowing. When the Pi starts a workout, the app starts the Watch
   app (or reads AirPods on its own), and the heart rate tile shows where
   the heart rate is coming from.
2. While the workout runs you get **Pause** and **End**.
3. When the workout ends, the Watch workout ends too. You get a summary
   with a chart, where the workout was sent, and the Strava upload. It's
   saved to Apple Health only if **Save rows to Apple Health** is on.

Past rows are under **Workout history**.

**Settings** (the gear) has everything:
- **This device:** Watch / AirPods heart rate, the Lock Screen live
  activity, and **Lock to portrait**.
- **Apple Health:** whether rows are saved there.
- **The Pi:** which heart rate wins when both are sending, the TICKR and
  the S4.
- **Strava, the export, software updates, logs and restarts.**

Connecting Strava opens Safari to sign in; that's the only web page
involved.

**iPad:** works the same, with AirPods heart rate. In landscape, the
workout, finish and home screens spread across the whole screen. iPadOS
doesn't let apps lock their own rotation, so use Control Centre's rotation
lock there instead of **Lock to portrait**. Apple Watch heart rate only
reaches the Watch's paired iPhone, so rowing with an iPad and a Watch needs
that iPhone nearby with BuoyCast open.

## Troubleshooting

**The app can't find the Pi.**
- Check that the phone and the Pi are on the same Wi-Fi network, and that
  Local Network access is on for BuoyCast.
- On a Mac on the same network, `dns-sd -B _buoycast._tcp` should list
  `BuoyCast on buoycast`.
- If it doesn't, check the advert file exists on the Pi:
  `ls /etc/avahi/services/buoycast.service`. Restarting BuoyCast writes
  it: `sudo systemctl restart buoycast`.
- You can always type the Pi's address instead.

**No heart rate from the Watch.** Open BuoyCast on the Watch once and
allow Health access there too. Heart rate only flows while a workout is
running on the Pi.

**"Untrusted Developer" when opening the app.** On the iPhone, go to
**Settings → General → VPN & Device Management**, tap your developer
account and trust it.

## Updating the Pi from source

Until a release newer than 0.3.2 is published, build a package from this
repo and install it on the Pi. From the repo root:

```bash
deploy/package.sh                                 # -> release/buoycast-<version>.tar.gz
scp release/buoycast-*.tar.gz <user>@buoycast.local:
ssh <user>@buoycast.local
sudo buoycast-update --tarball ~/buoycast-<version>.tar.gz --force
```

`--force` is needed when the package has the same version number as the
one already installed.

## How it fits together

See [docs/ios-app-plan.md](../docs/ios-app-plan.md) for the design and the
`/ws/hr` contract in [docs/architecture-plan.md](../docs/architecture-plan.md).

```
BuoyCast/        iPhone/iPad app: screens (Views/, Workout/), Pi API and
                 sockets (Pi/), HealthKit (Health/)
BuoyCastWidgets/ Live Activity (Lock Screen and Dynamic Island)
BuoyCastWatch/   Watch app: workout session mirrored to the iPhone
Shared/          Message formats and the workout session wrapper (app + Watch)
ActivityShared/  Live Activity data, views, colours and formatting (app + widget)
BuoyCastTests/   Unit tests (no HealthKit or network needed)
Config/          Build settings; your own values go in Local.xcconfig
```

Run the tests:

```bash
xcodebuild test -project BuoyCast.xcodeproj -scheme BuoyCast \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' CODE_SIGNING_ALLOWED=NO
```

Heart rate can only be tried on real devices; the Simulator has no Watch
or AirPods sensors. Everything else works in the Simulator: run
`python -m src.main --simulate` on your Mac and point the app at the Mac's
address.
