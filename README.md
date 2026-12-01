# Venu Plus

A watch app for the **Garmin Venu 3 / 3S** plus companion apps for **Android**
and **iPhone**. It shows the health data the watch collects, runs flexible
custom workouts, gets your raw data out, and connects the watch to your own
services.

```
watch/     Connect IQ watch app (Monkey C), Venu 3 & 3S
android/   Companion app (Kotlin, Jetpack Compose, Connect IQ SDK 2.4.0)
ios/       Companion app (SwiftUI, Swift Charts, Garmin ConnectIQ package)
docs/      PROTOCOL.md: message and webhook formats
```

## What it adds over the stock experience

| Area | Watch | Phone |
|---|---|---|
| **Health dashboard** | Overview of HR, resting HR, Body Battery, stress, SpO2, respiration and steps. Swipe for 4/12/24 h trend charts of HR, stress, Body Battery, SpO2 and skin temperature, with min/avg/max | 24 h, 7 day and 30 day charts with up to 90 days of history kept on the phone |
| **Live HRV** | Beat-to-beat RMSSD, SDNN, a 0–100 HRV score and an R-R tachogram, computed live from the optical sensor, with artifact filtering | – |
| **Custom workouts** | Interval, EMOM, strength and breathing workouts. Open-ended "tap when done" sets, per-workout high/low HR alerts, HR zones, vibration and tone cues. Records a **real activity** that syncs to Garmin Connect and Strava, plus extra FIT fields: `hrv_rmssd` (every second), `phase` and `avg_hrv_rmssd` | Workout editor that sends workouts to the watch, and workout history |
| **Data export** | POSTs JSON to your webhook on demand, or **in the background every N minutes**, even when the app is closed | Auto-forwards every sync to your webhook, plus CSV export (health and workouts) through the share sheet |
| **Smart integrations** | "Quick actions": one-tap HTTP requests such as Home Assistant, n8n, IFTTT or your own API, with live values (`$hr`, `$stress`, `$bb`, `$rmssd`...) filled into the body | Action editor with templates and a "Test from phone" button |

### Watch controls
* **Dashboard:** swipe up/down to change page. Tap a chart to change its time
  range. Tap the HRV page to reset it. Tap the overview or press the top
  button to open the menu.
* **Workout:** tap the screen or press the back button to lap or move to the
  next phase. The top button pauses. Back while paused opens Resume / Save /
  Discard. Swipes are disabled so a workout can't be closed by accident.

---

## 1. Build and install the watch app

1. Install the [Connect IQ SDK Manager](https://developer.garmin.com/connect-iq/sdk/),
   then download the latest SDK and the **Venu 3** and **Venu 3S** device files.
2. Install VS Code with the **Monkey C** extension. Run *Monkey C: Generate
   a Developer Key* once.
3. Open the `watch/` folder in VS Code.
   * **Simulator:** *Run → Start Debugging* and choose `venu3`. In the
     simulator, *Simulation → FIT Data / Sensor history* gives the charts
     something to show.
   * **On your watch:** *Monkey C: Build for Device* → `venu3`. Plug the watch
     in by USB and copy the `.prg` file into `GARMIN/APPS/`. It appears in
     the watch's app list as **Venu Plus**.

   From the command line:
   ```sh
   monkeyc -f watch/monkey.jungle -d venu3 -o VenuPlus.prg -y developer_key.der
   ```
4. Settings (webhook, background export, HR alerts, 3 simple quick actions) are
   in **Garmin Connect → Devices → Venu 3 → Connect IQ apps → Venu Plus →
   Settings**. Sideloaded apps only get these settings once the app is on the
   Connect IQ Store (it can be a private beta listing). Without that, use the
   phone app to configure actions and forwarding.

## 2. Android companion

Requirements: Android Studio (Ladybug or newer), and the Garmin Connect app on
the phone with the watch paired.

```sh
cd android
./gradlew installDebug        # or open the folder in Android Studio and press Run
```

## 3. iPhone companion

Requirements: a Mac with Xcode 15+,
[XcodeGen](https://github.com/yonaskolb/XcodeGen), and Garmin Connect on the
iPhone.

```sh
brew install xcodegen
cd ios && xcodegen          # creates VenuPlus.xcodeproj and pulls the ConnectIQ package
open VenuPlus.xcodeproj     # pick your signing team, then Run on your iPhone
```
On first launch, go to **Settings → Choose watch in Garmin Connect**.
Garmin Connect opens and returns to Venu Plus with your Venu 3 selected.

## 4. Using it together

1. Open **Venu Plus** on the watch. Phone messages only arrive while the
   watch app is open; this is a Connect IQ rule.
2. Phone app → **Workouts / Actions → Send to watch**.
3. Watch → **menu → Send to phone**, or phone → **Sync from watch**.
4. Optional: set a webhook (phone **Settings**, or watch settings for
   background export). The payload format is in
   [`docs/PROTOCOL.md`](docs/PROTOCOL.md). Receivers should dedupe by
   timestamp.

## Limits set by Garmin (not by this app)

* Third-party apps **can't replace Garmin Connect** or read its cloud data.
  Sleep stages, training readiness, VO2max and HRV status nights are not
  available to Connect IQ. Everything here comes from the watch's on-device
  sensor history and live sensors.
* Background export runs at most every 5 minutes and has a small memory
  budget, so it sends 48 points per series. Foreground syncs send 144.
* Web requests go through the phone's Garmin Connect app and must be
  **https**.
* SpO2 and skin-temperature history only exist if those features are turned
  on in the watch's settings.

## Status

This is a first version. **None of the three apps has been compiled or run
yet.** The cloud environment it was written in can't download the Connect IQ
SDK or the Android SDK. Code was written against the documented APIs, and the
signatures of Garmin's Android and iOS SDKs were checked against the actual
SDK files. Expect a round of small fixes on the first build.
