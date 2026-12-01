import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.Math;
import Toybox.SensorHistory;
import Toybox.Time;
import Toybox.UserProfile;

// Read-only access to everything the Venu 3 exposes about the wearer's health.
// Used by the dashboard (foreground) and the exporter (background), so it is
// annotated (:background) and avoids any UI dependencies.
(:background)
module HealthData {

    // Series kinds understood by series()/latest(). Order = dashboard order.
    const KINDS = ["hr", "stress", "bb", "spo2", "temp"];

    // ------------------------------------------------------------------ current

    // A compact dictionary of "right now" values. Missing values are omitted.
    function snapshot() as Dictionary {
        var out = {"ts" => Time.now().value()};

        put(out, "hr", currentHeartRate());
        put(out, "stress", currentStress());
        put(out, "bb", latest("bb"));
        put(out, "spo2", latest("spo2"));
        put(out, "temp", latest("temp"));

        var profile = UserProfile.getProfile();
        if (profile != null) {
            if (profile has :restingHeartRate) {
                put(out, "restHr", profile.restingHeartRate);
            }
        }

        var info = ActivityMonitor.getInfo();
        if (info != null) {
            put(out, "steps", info.steps);
            put(out, "stepGoal", info.stepGoal);
            put(out, "cal", info.calories);
            if (info has :floorsClimbed) {
                put(out, "floors", info.floorsClimbed);
            }
            if (info has :activeMinutesDay && info.activeMinutesDay != null) {
                put(out, "activeMin", info.activeMinutesDay.total);
            }
            if (info has :respirationRate) {
                put(out, "resp", info.respirationRate);
            }
            if (info has :timeToRecovery) {
                put(out, "recoveryH", info.timeToRecovery);
            }
            if (info.distance != null) {
                put(out, "distM", info.distance / 100); // cm -> m
            }
        }
        return out;
    }

    function currentHeartRate() as Number? {
        try {
            var ai = Activity.getActivityInfo();
            if (ai != null && ai.currentHeartRate != null) {
                return ai.currentHeartRate;
            }
        } catch (e) {
        }
        var v = latest("hr");
        return (v != null) ? v.toNumber() : null;
    }

    function currentStress() as Number? {
        var info = ActivityMonitor.getInfo();
        if (info != null && (info has :stressScore) && info.stressScore != null) {
            return info.stressScore;
        }
        var v = latest("stress");
        return (v != null) ? v.toNumber() : null;
    }

    // Most recent valid sample for a kind, or null.
    function latest(kind as String) as Numeric? {
        var it = iterator(kind, {:period => 1, :order => SensorHistory.ORDER_NEWEST_FIRST});
        if (it == null) {
            return null;
        }
        var s = it.next();
        return (s != null) ? s.data : null;
    }

    // ------------------------------------------------------------------ history

    // Returns {"t" => [epoch...], "v" => [value...]} oldest first, averaged into
    // at most maxPoints time buckets so memory stays bounded on long periods.
    function series(kind as String, seconds as Number, maxPoints as Number) as Dictionary {
        var times = [] as Array<Number>;
        var values = [] as Array<Numeric>;
        var it = iterator(kind, {
            :period => new Time.Duration(seconds),
            :order => SensorHistory.ORDER_OLDEST_FIRST
        });
        if (it == null) {
            return {"t" => times, "v" => values};
        }

        var start = Time.now().value() - seconds;
        var bucket = seconds / (maxPoints > 0 ? maxPoints : 1);
        if (bucket < 1) {
            bucket = 1;
        }
        var curIdx = -1;
        var sum = 0.0;
        var count = 0;

        var s = it.next();
        while (s != null) {
            if (s.data != null && s.when != null) {
                var idx = (s.when.value() - start) / bucket;
                if (idx != curIdx && count > 0) {
                    times.add(start + curIdx * bucket + bucket / 2);
                    values.add(roundFor(kind, sum / count));
                    sum = 0.0;
                    count = 0;
                }
                curIdx = idx;
                sum += s.data.toFloat();
                count++;
            }
            s = it.next();
        }
        if (count > 0) {
            times.add(start + curIdx * bucket + bucket / 2);
            values.add(roundFor(kind, sum / count));
        }
        return {"t" => times, "v" => values};
    }

    // Min / max / average of a series' values, or null if empty.
    function stats(values as Array) as Dictionary? {
        if (values.size() == 0) {
            return null;
        }
        var mn = values[0];
        var mx = values[0];
        var sum = 0.0;
        for (var i = 0; i < values.size(); i++) {
            var v = values[i];
            if (v < mn) { mn = v; }
            if (v > mx) { mx = v; }
            sum += v;
        }
        return {"min" => mn, "max" => mx, "avg" => sum / values.size()};
    }

    function isSupported(kind as String) as Boolean {
        if (kind.equals("resp")) {
            var info = ActivityMonitor.getInfo();
            return info != null && (info has :respirationRate);
        }
        return iterator(kind, {:period => 1}) != null;
    }

    // ------------------------------------------------------------------ helpers

    function iterator(kind as String, opts as Dictionary) {
        if (!(Toybox has :SensorHistory)) {
            return null;
        }
        if (kind.equals("hr") && (SensorHistory has :getHeartRateHistory)) {
            return SensorHistory.getHeartRateHistory(opts);
        }
        if (kind.equals("stress") && (SensorHistory has :getStressHistory)) {
            return SensorHistory.getStressHistory(opts);
        }
        if (kind.equals("bb") && (SensorHistory has :getBodyBatteryHistory)) {
            return SensorHistory.getBodyBatteryHistory(opts);
        }
        if (kind.equals("spo2") && (SensorHistory has :getOxygenSaturationHistory)) {
            return SensorHistory.getOxygenSaturationHistory(opts);
        }
        if (kind.equals("temp") && (SensorHistory has :getTemperatureHistory)) {
            return SensorHistory.getTemperatureHistory(opts);
        }
        if (kind.equals("elev") && (SensorHistory has :getElevationHistory)) {
            return SensorHistory.getElevationHistory(opts);
        }
        if (kind.equals("press") && (SensorHistory has :getPressureHistory)) {
            return SensorHistory.getPressureHistory(opts);
        }
        return null;
    }

    // Temperature keeps one decimal; everything else is an integer.
    function roundFor(kind as String, v as Float) as Numeric {
        if (kind.equals("temp")) {
            return Math.round(v * 10.0) / 10.0;
        }
        return Math.round(v).toNumber();
    }

    function put(d as Dictionary, key as String, v) as Void {
        if (v != null) {
            d.put(key, v);
        }
    }
}
