# Venu Plus message protocol

The watch app and the phone apps talk through Garmin's Connect IQ bridge (it
runs inside the Garmin Connect app on the phone). Messages are plain
dictionaries and arrays, serialized by the SDKs. The same `health` payload is
also POSTed as JSON to your webhook.

**App UUID:** `1cf5c75b-b48e-4a98-9021-438e113d44ac`. It's set in
`watch/manifest.xml`, `android/.../GarminBridge.kt` and
`ios/VenuPlus/GarminBridge.swift`. If you change it, change it in all three.

## Watch → phone (and webhook)

### `health`
Sent by **Send to phone**, by `requestSync`, by **Export to webhook**, and by
the background export.

```json
{
  "type": "health", "v": 1,
  "sent": 1764580000, "periodSec": 86400, "device": "006-B4260-00",
  "now": {
    "ts": 1764580000, "hr": 62, "restHr": 51, "stress": 24, "bb": 71,
    "spo2": 97, "temp": 31.2, "resp": 14, "steps": 8123, "stepGoal": 9000,
    "cal": 1850, "floors": 6, "activeMin": 41, "recoveryH": 12, "distM": 6120
  },
  "series": {
    "hr":     {"t": [1764493800, 1764494400], "v": [58, 61]},
    "stress": {"t": [...], "v": [...]},
    "bb":     {"t": [...], "v": [...]},
    "spo2":   {"t": [...], "v": [...]},
    "temp":   {"t": [...], "v": [...]}
  }
}
```

* Timestamps are Unix seconds (UTC). Series values are averaged into time
  buckets (up to 144 points per series in the foreground, 48 in the
  background).
* Any field can be missing if the watch has no data for it.
* Background exports overlap the previous run by 5 minutes, so receivers
  should **dedupe by timestamp**.

### `workout`
Sent when a workout is saved.

```json
{"type": "workout", "name": "Tabata", "start": 1764580000, "durationSec": 1440,
 "phasesDone": 17, "phasesTotal": 17, "avgHr": 148, "maxHr": 176, "avgRmssd": 21}
```

### `ack` / `pong`
`{"type": "ack", "cmd": "setWorkouts", "count": 5}` and `{"type": "pong", "ts": ...}`

## Phone → watch

| cmd | payload | effect |
|---|---|---|
| `setWorkouts` | `{"cmd": "setWorkouts", "workouts": [Workout...]}` | Replaces the watch's workout list |
| `setActions` | `{"cmd": "setActions", "actions": [Action...]}` | Replaces the phone-pushed quick actions |
| `requestSync` | `{"cmd": "requestSync", "hours": 24}` | Watch replies with a `health` message (1–48 h) |
| `ping` | `{"cmd": "ping"}` | Watch replies `pong` |

The watch app must be **open** to receive phone messages. That's a Connect
IQ rule for watch apps.

### Workout
```json
{
  "name": "Tabata", "sport": 10, "subSport": 26, "gps": false,
  "warmup": 120, "cooldown": 120, "rounds": 8,
  "steps": [{"name": "Work", "sec": 20, "kind": "work"},
            {"name": "Rest", "sec": 10, "kind": "rest"}],
  "hrHigh": 0, "hrLow": 0
}
```
* `sec: 0` means the step is open-ended: it lasts until you tap, which suits
  strength sets.
* `kind` is one of `warmup`, `work`, `rest`, `cooldown`, `breathe`. It sets
  the screen color and the alert pattern.
* `sport` and `subSport` are FIT numbers: 0 generic, 1 running, 2 cycling,
  10 training. Sub-sports: 20 strength, 26 cardio.
* The trailing rest of the last round is skipped automatically.

### Action
```json
{
  "name": "Bedroom lights off",
  "url": "https://ha.example.com/api/services/light/turn_off",
  "method": "POST",
  "token": "<long-lived token>",
  "headers": {"X-Extra": "1"},
  "body": {"entity_id": "light.bedroom", "hr": "$hr"}
}
```
String values in `body` that start with `$` are replaced on the watch with
live data: `$hr`, `$stress`, `$bb`, `$spo2`, `$steps`, `$resp`, `$restHr`,
`$rmssd` and `$ts`.

> URLs must be **https**. On iPhone, Garmin Connect blocks plain http.
