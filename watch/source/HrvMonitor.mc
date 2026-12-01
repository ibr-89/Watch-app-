import Toybox.Lang;
import Toybox.Math;
import Toybox.Sensor;

// Live beat-to-beat heart-rate variability from the optical sensor.
// Garmin's stock UI only shows an overnight HRV status; this computes RMSSD /
// SDNN continuously from raw R-R intervals so it can be shown live and written
// into workout FIT files.
//
// Connect IQ allows only one sensor-data listener per app, so this is a
// shared singleton (see HrvMonitor.get()).
class HrvMonitor {

    private static var _instance as HrvMonitor?;

    const WINDOW = 120;       // number of R-R intervals kept (~1.5-2 minutes)
    const MIN_RR = 300;       // ms  (200 bpm)
    const MAX_RR = 2000;      // ms  (30 bpm)
    const MAX_JUMP = 0.25;    // reject beats differing >25% from previous (artifacts)

    private var _rr as Array<Number> = [];
    private var _users as Number = 0;
    private var _lastAccepted as Number = 0;
    private var _rejected as Number = 0;

    static function get() as HrvMonitor {
        if (_instance == null) {
            _instance = new HrvMonitor();
        }
        return _instance as HrvMonitor;
    }

    function initialize() {
    }

    // Reference-counted start/stop so dashboard and workout can share it.
    function start() as Void {
        _users++;
        if (_users > 1) {
            return;
        }
        if (!(Sensor has :registerSensorDataListener)) {
            return;
        }
        try {
            Sensor.registerSensorDataListener(method(:onSensorData), {
                :period => 1,
                :heartBeatIntervals => {:enabled => true}
            });
        } catch (e) {
            _users = 0;
        }
    }

    function stop() as Void {
        if (_users == 0) {
            return;
        }
        _users--;
        if (_users == 0 && (Sensor has :unregisterSensorDataListener)) {
            Sensor.unregisterSensorDataListener();
        }
    }

    function reset() as Void {
        _rr = [];
        _lastAccepted = 0;
        _rejected = 0;
    }

    function onSensorData(data as Sensor.SensorData) as Void {
        var hrd = data.heartRateData;
        if (hrd == null || hrd.heartBeatIntervals == null) {
            return;
        }
        var beats = hrd.heartBeatIntervals;
        for (var i = 0; i < beats.size(); i++) {
            addInterval(beats[i]);
        }
    }

    function addInterval(rr as Number) as Void {
        if (rr < MIN_RR || rr > MAX_RR) {
            _rejected++;
            return;
        }
        if (_lastAccepted > 0) {
            var diff = (rr - _lastAccepted).abs().toFloat() / _lastAccepted;
            if (diff > MAX_JUMP) {
                _rejected++;
                _lastAccepted = rr; // re-anchor so one artifact doesn't block forever
                return;
            }
        }
        _lastAccepted = rr;
        _rr.add(rr);
        if (_rr.size() > WINDOW) {
            _rr = _rr.slice(_rr.size() - WINDOW, null);
        }
    }

    function sampleCount() as Number {
        return _rr.size();
    }

    // Root mean square of successive differences (ms). Parasympathetic marker.
    function rmssd() as Float? {
        if (_rr.size() < 10) {
            return null;
        }
        var sum = 0.0;
        for (var i = 1; i < _rr.size(); i++) {
            var d = (_rr[i] - _rr[i - 1]).toFloat();
            sum += d * d;
        }
        return Math.sqrt(sum / (_rr.size() - 1));
    }

    // Standard deviation of N-N intervals (ms). Overall variability.
    function sdnn() as Float? {
        if (_rr.size() < 10) {
            return null;
        }
        var mean = meanRr();
        var sum = 0.0;
        for (var i = 0; i < _rr.size(); i++) {
            var d = _rr[i] - mean;
            sum += d * d;
        }
        return Math.sqrt(sum / _rr.size());
    }

    function meanRr() as Float {
        if (_rr.size() == 0) {
            return 0.0;
        }
        var sum = 0.0;
        for (var i = 0; i < _rr.size(); i++) {
            sum += _rr[i];
        }
        return sum / _rr.size();
    }

    // 0-100 "readiness" scale from ln(RMSSD), the common HRV-app convention
    // (ln(rmssd) * 20, clamped). Comparable only to your own baseline.
    function readiness() as Number? {
        var r = rmssd();
        if (r == null || r <= 0) {
            return null;
        }
        var score = (Math.ln(r) * 20.0).toNumber();
        if (score < 0) { score = 0; }
        if (score > 100) { score = 100; }
        return score;
    }

    // Fraction of beats discarded as artifacts (0..1); high = poor signal.
    function artifactRate() as Float {
        var total = _rr.size() + _rejected;
        return total == 0 ? 0.0 : _rejected.toFloat() / total;
    }

    function intervals() as Array<Number> {
        return _rr;
    }
}
