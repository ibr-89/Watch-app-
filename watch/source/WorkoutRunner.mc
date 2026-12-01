import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Attention;
import Toybox.FitContributor;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Time;
import Toybox.Timer;
import Toybox.UserProfile;
import Toybox.WatchUi;

// Runs an interval workout: timing, alerts, laps, HR-zone alerts, and records
// a real activity (FIT file) that syncs to Garmin Connect / Strava as usual.
// Extra FIT fields written every second:
//   hrv_rmssd (ms)  live HRV - not recorded by stock activities
//   phase           index of the current workout phase
class WorkoutRunner {

    enum {
        STATE_READY,
        STATE_RUNNING,
        STATE_PAUSED,
        STATE_DONE
    }

    var workout as Dictionary;
    var phases as Array<Dictionary>;
    var index as Number = 0;
    var phaseElapsed as Number = 0;
    var totalElapsed as Number = 0;
    var state as Number = STATE_READY;
    var heartRate as Number? = null;
    var zone as Number = 0;

    private var _session = null;
    private var _timer as Timer.Timer?;
    private var _rmssdField = null;
    private var _phaseField = null;
    private var _avgRmssdField = null;
    private var _zones as Array<Number>? = null;
    private var _hrHigh as Number = 0;
    private var _hrLow as Number = 0;
    private var _lastHrAlert as Number = 0;
    private var _gps as Boolean = false;

    // summary accumulators
    private var _hrSum as Number = 0;
    private var _hrCount as Number = 0;
    private var _hrMax as Number = 0;
    private var _rmssdSum as Float = 0.0;
    private var _rmssdCount as Number = 0;
    private var _startedAt as Number = 0;

    function initialize(w as Dictionary) {
        workout = w;
        phases = WorkoutStore.expand(w);
        _hrHigh = WorkoutStore.num(w["hrHigh"], 0);
        _hrLow = WorkoutStore.num(w["hrLow"], 0);
        if (_hrHigh == 0) { _hrHigh = Settings.getNumber("hrHigh", 0); }
        if (_hrLow == 0) { _hrLow = Settings.getNumber("hrLow", 0); }
        _gps = w["gps"] == true;
        if (UserProfile has :getHeartRateZones) {
            _zones = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_GENERIC);
        }
    }

    // ------------------------------------------------------------ lifecycle

    function start() as Void {
        if (state != STATE_READY) {
            return;
        }
        if (Toybox has :ActivityRecording) {
            _session = ActivityRecording.createSession({
                :name => workout["name"] != null ? workout["name"] : "Venu Plus",
                :sport => WorkoutStore.num(workout["sport"], WorkoutStore.SPORT_TRAINING),
                :subSport => WorkoutStore.num(workout["subSport"], 0)
            });
            createFitFields();
            _session.start();
        }
        if (_gps && (Toybox has :Position)) {
            Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        }
        HrvMonitor.get().reset();
        HrvMonitor.get().start();
        _startedAt = Time.now().value();
        state = STATE_RUNNING;
        _timer = new Timer.Timer();
        (_timer as Timer.Timer).start(method(:tick), 1000, true);
        alertPhaseStart();
    }

    function onPosition(info as Position.Info) as Void {
        // Location is recorded into the FIT file by the session automatically.
    }

    private function createFitFields() as Void {
        if (_session == null) {
            return;
        }
        try {
            _rmssdField = _session.createField("hrv_rmssd", 0, FitContributor.DATA_TYPE_UINT16,
                {:mesgType => FitContributor.MESG_TYPE_RECORD, :units => "ms"});
            _phaseField = _session.createField("phase", 1, FitContributor.DATA_TYPE_UINT8,
                {:mesgType => FitContributor.MESG_TYPE_RECORD, :units => ""});
            _avgRmssdField = _session.createField("avg_hrv_rmssd", 2, FitContributor.DATA_TYPE_UINT16,
                {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "ms"});
        } catch (e) {
            _rmssdField = null;
            _phaseField = null;
            _avgRmssdField = null;
        }
    }

    function togglePause() as Void {
        if (state == STATE_RUNNING) {
            state = STATE_PAUSED;
            if (_session != null) { _session.stop(); }
            vibe(50, 300);
        } else if (state == STATE_PAUSED) {
            state = STATE_RUNNING;
            if (_session != null) { _session.start(); }
            vibe(50, 300);
        }
        WatchUi.requestUpdate();
    }

    // Finish and save (true) or discard (false). Returns a summary dictionary.
    function finish(save as Boolean) as Dictionary {
        if (_timer != null) {
            (_timer as Timer.Timer).stop();
            _timer = null;
        }
        var result = summary();
        if (_session != null) {
            if (_avgRmssdField != null && _rmssdCount > 0) {
                _avgRmssdField.setData((_rmssdSum / _rmssdCount).toNumber());
            }
            if (_session.isRecording()) {
                _session.stop();
            }
            if (save) {
                _session.save();
            } else {
                _session.discard();
            }
            _session = null;
        }
        if (_gps && (Toybox has :Position)) {
            Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        }
        HrvMonitor.get().stop();
        state = STATE_DONE;
        if (save) {
            PhoneLink.sendWorkoutSummary(result);
        }
        return result;
    }

    function summary() as Dictionary {
        return {
            "name" => workout["name"],
            "start" => _startedAt,
            "durationSec" => totalElapsed,
            "phasesDone" => index,
            "phasesTotal" => phases.size(),
            "avgHr" => _hrCount > 0 ? _hrSum / _hrCount : null,
            "maxHr" => _hrMax > 0 ? _hrMax : null,
            "avgRmssd" => _rmssdCount > 0 ? (_rmssdSum / _rmssdCount).toNumber() : null
        };
    }

    // ------------------------------------------------------------ timing

    function tick() as Void {
        sampleHeartRate();
        if (state != STATE_RUNNING) {
            WatchUi.requestUpdate();
            return;
        }
        phaseElapsed++;
        totalElapsed++;
        recordFitFields();

        var p = currentPhase();
        if (p != null) {
            var sec = p["sec"] as Number;
            if (sec > 0) {
                var remaining = sec - phaseElapsed;
                if (remaining <= 0) {
                    advance();
                } else if (remaining <= 3) {
                    countdownBeep();
                }
            }
        }
        checkHrAlerts();
        WatchUi.requestUpdate();
    }

    // Move to the next phase (also used for manual "lap" on open-ended sets).
    function advance() as Void {
        if (state == STATE_DONE || state == STATE_READY) {
            return;
        }
        if (_session != null && _session.isRecording()) {
            _session.addLap();
        }
        index++;
        phaseElapsed = 0;
        if (index >= phases.size()) {
            state = STATE_PAUSED; // stop the clock; user chooses save/discard
            if (_session != null && _session.isRecording()) {
                _session.stop();
            }
            alertComplete();
            WatchUi.pushView(new WorkoutFinishMenu(true), new WorkoutFinishDelegate(self), WatchUi.SLIDE_UP);
        } else {
            alertPhaseStart();
        }
        WatchUi.requestUpdate();
    }

    function isComplete() as Boolean {
        return index >= phases.size();
    }

    function currentPhase() as Dictionary? {
        return index < phases.size() ? phases[index] : null;
    }

    function nextPhase() as Dictionary? {
        return index + 1 < phases.size() ? phases[index + 1] : null;
    }

    function remaining() as Number? {
        var p = currentPhase();
        if (p == null || (p["sec"] as Number) == 0) {
            return null;
        }
        return (p["sec"] as Number) - phaseElapsed;
    }

    // ------------------------------------------------------------ sensors

    private function sampleHeartRate() as Void {
        var info = Activity.getActivityInfo();
        heartRate = (info != null) ? info.currentHeartRate : null;
        if (heartRate != null && state == STATE_RUNNING) {
            _hrSum += heartRate;
            _hrCount++;
            if (heartRate > _hrMax) { _hrMax = heartRate; }
        }
        zone = zoneFor(heartRate);
    }

    function zoneFor(hr as Number?) as Number {
        if (hr == null || _zones == null) {
            return 0;
        }
        var z = _zones as Array<Number>;
        // z = [z1 min, z1 max, z2 max, z3 max, z4 max, z5 max]
        for (var i = z.size() - 1; i >= 1; i--) {
            if (hr > z[i - 1]) {
                return i;
            }
        }
        return 0;
    }

    private function recordFitFields() as Void {
        var r = HrvMonitor.get().rmssd();
        if (r != null) {
            _rmssdSum += r;
            _rmssdCount++;
        }
        if (_rmssdField != null) {
            _rmssdField.setData(r != null ? r.toNumber() : 0);
        }
        if (_phaseField != null) {
            _phaseField.setData(index);
        }
    }

    private function checkHrAlerts() as Void {
        if (heartRate == null) {
            return;
        }
        var now = totalElapsed;
        if (now - _lastHrAlert < 30) {
            return; // at most every 30 s
        }
        var hr = heartRate as Number;
        if (_hrHigh > 0 && hr > _hrHigh) {
            _lastHrAlert = now;
            vibe(100, 1000);
            tone(:TONE_ALERT_HI);
        } else if (_hrLow > 0 && hr < _hrLow) {
            var p = currentPhase();
            // Low HR only matters during work phases.
            if (p != null && "work".equals(p["kind"])) {
                _lastHrAlert = now;
                vibe(60, 600);
                tone(:TONE_ALERT_LO);
            }
        }
    }

    // ------------------------------------------------------------ alerts

    private function alertPhaseStart() as Void {
        var p = currentPhase();
        if (p == null) {
            return;
        }
        var kind = p["kind"];
        if ("breathe".equals(kind)) {
            vibe(30, 150);
        } else if ("work".equals(kind)) {
            if (Attention has :vibrate) {
                Attention.vibrate([
                    new Attention.VibeProfile(100, 300),
                    new Attention.VibeProfile(0, 150),
                    new Attention.VibeProfile(100, 300)
                ]);
            }
            tone(:TONE_START);
        } else {
            vibe(70, 500);
            tone(:TONE_LAP);
        }
    }

    private function countdownBeep() as Void {
        var p = currentPhase();
        if (p != null && "breathe".equals(p["kind"])) {
            return; // keep breathing sessions quiet
        }
        tone(:TONE_KEY);
        vibe(40, 100);
    }

    private function alertComplete() as Void {
        vibe(100, 1500);
        tone(:TONE_SUCCESS);
    }

    private function vibe(strength as Number, ms as Number) as Void {
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(strength, ms)]);
        }
    }

    // Plays an Attention tone by symbol if the device supports it.
    private function tone(sym as Symbol) as Void {
        if (!(Attention has :playTone)) {
            return;
        }
        var t = null;
        if (sym == :TONE_START) { t = Attention.TONE_START; }
        else if (sym == :TONE_LAP) { t = Attention.TONE_LAP; }
        else if (sym == :TONE_KEY) { t = Attention.TONE_KEY; }
        else if (sym == :TONE_SUCCESS) { t = Attention.TONE_SUCCESS; }
        else if (sym == :TONE_ALERT_HI) { t = Attention.TONE_ALERT_HI; }
        else if (sym == :TONE_ALERT_LO) { t = Attention.TONE_ALERT_LO; }
        if (t != null) {
            Attention.playTone(t);
        }
    }
}
