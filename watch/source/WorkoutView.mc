import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// In-workout screen.
//   tap screen / back button  -> next phase (lap), like Garmin's lap key
//   top button                -> pause / resume
//   back while paused         -> finish menu (resume / save / discard)
class WorkoutView extends WatchUi.View {

    private var _runner as WorkoutRunner;

    function initialize(runner as WorkoutRunner) {
        View.initialize();
        _runner = runner;
    }

    function kindColor(kind) as Number {
        if ("work".equals(kind)) { return 0xFF5030; }
        if ("rest".equals(kind)) { return 0x30A0FF; }
        if ("breathe".equals(kind)) { return 0x40E0D0; }
        return 0xFFC020; // warmup / cooldown
    }

    function zoneColor(z as Number) as Number {
        if (z == 1) { return 0x9AA0A8; }
        if (z == 2) { return 0x30A0FF; }
        if (z == 3) { return 0x50E070; }
        if (z == 4) { return 0xFFA020; }
        if (z == 5) { return 0xFF3040; }
        return Draw.FG;
    }

    function fmtTime(sec as Number) as String {
        if (sec < 0) { sec = 0; }
        var h = sec / 3600;
        var m = (sec % 3600) / 60;
        var s = sec % 60;
        if (h > 0) {
            return h + ":" + m.format("%02d") + ":" + s.format("%02d");
        }
        return m + ":" + s.format("%02d");
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        Draw.clear(dc);
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var r = _runner;
        var p = r.currentPhase();

        if (p == null) {
            Draw.text(dc, cx, h * 0.40, Graphics.FONT_MEDIUM, "Complete", Draw.C_HRV);
            Draw.text(dc, cx, h * 0.55, Graphics.FONT_SMALL, fmtTime(r.totalElapsed), Draw.FG);
            return;
        }

        var color = kindColor(p["kind"]);
        var sec = p["sec"] as Number;

        // Phase progress ring
        var pct = sec > 0 ? r.phaseElapsed.toFloat() / sec : 0.0;
        Draw.ring(dc, pct, color, 12, 2);

        // Round counter
        var round = p["round"] as Number;
        var top = round > 0 ? "Round " + round + "/" + p["rounds"] : "";
        Draw.text(dc, cx, h * 0.13, Graphics.FONT_XTINY, top, Draw.DIM);

        // Phase name
        Draw.text(dc, cx, h * 0.23, Graphics.FONT_MEDIUM, p["name"] as String, color);

        // Big timer: remaining (timed) or elapsed (open-ended)
        var rem = r.remaining();
        var big = rem != null ? fmtTime(rem) : fmtTime(r.phaseElapsed);
        Draw.text(dc, cx, h * 0.42, Graphics.FONT_NUMBER_THAI_HOT, big, Draw.FG);
        if (rem == null) {
            Draw.text(dc, cx, h * 0.56, Graphics.FONT_XTINY, "tap when done", Draw.DIM);
        }

        // Heart rate + zone
        var hr = r.heartRate;
        var zc = zoneColor(r.zone);
        Draw.text(dc, cx - w * 0.14, h * 0.66, Graphics.FONT_MEDIUM, Draw.fmt(hr, 0), zc);
        Draw.text(dc, cx - w * 0.14, h * 0.74, Graphics.FONT_XTINY, r.zone > 0 ? "Z" + r.zone : "bpm", Draw.DIM);

        // Live HRV
        var rmssd = HrvMonitor.get().rmssd();
        Draw.text(dc, cx + w * 0.14, h * 0.66, Graphics.FONT_MEDIUM, Draw.fmt(rmssd, 0), Draw.C_HRV);
        Draw.text(dc, cx + w * 0.14, h * 0.74, Graphics.FONT_XTINY, "HRV ms", Draw.DIM);

        // Next phase + total
        var next = r.nextPhase();
        var foot = "Total " + fmtTime(r.totalElapsed);
        if (next != null) {
            var ns = next["sec"] as Number;
            foot = "Next: " + next["name"] + (ns > 0 ? " " + fmtTime(ns) : "");
        }
        Draw.text(dc, cx, h * 0.85, Graphics.FONT_XTINY, foot, Draw.DIM);

        if (r.state == WorkoutRunner.STATE_PAUSED && !r.isComplete()) {
            dc.setColor(0x000000, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(cx - w * 0.25, h * 0.36, w * 0.5, h * 0.13, 12);
            Draw.text(dc, cx, h * 0.425, Graphics.FONT_MEDIUM, "PAUSED", 0xFFC020);
        }
    }
}

class WorkoutDelegate extends WatchUi.BehaviorDelegate {

    private var _runner as WorkoutRunner;

    function initialize(runner as WorkoutRunner) {
        BehaviorDelegate.initialize();
        _runner = runner;
    }

    function onTap(evt as WatchUi.ClickEvent) as Boolean {
        if (_runner.state == WorkoutRunner.STATE_RUNNING) {
            _runner.advance();
        }
        return true;
    }

    // Top button
    function onSelect() as Boolean {
        _runner.togglePause();
        return true;
    }

    // Bottom button: lap while running, finish menu while paused.
    function onBack() as Boolean {
        if (_runner.state == WorkoutRunner.STATE_RUNNING) {
            _runner.advance();
        } else {
            WatchUi.pushView(new WorkoutFinishMenu(_runner.isComplete()),
                             new WorkoutFinishDelegate(_runner), WatchUi.SLIDE_UP);
        }
        return true;
    }

    // Disable page swipes during a workout so it can't be left by accident.
    function onNextPage() as Boolean { return true; }
    function onPreviousPage() as Boolean { return true; }
}

class WorkoutFinishMenu extends WatchUi.Menu2 {
    function initialize(complete as Boolean) {
        Menu2.initialize({:title => complete ? "Workout complete" : "Paused"});
        if (!complete) {
            addItem(new WatchUi.MenuItem("Resume", null, :resume, null));
        }
        addItem(new WatchUi.MenuItem("Save", "Syncs to Garmin Connect", :save, null));
        addItem(new WatchUi.MenuItem("Discard", null, :discard, null));
    }
}

class WorkoutFinishDelegate extends WatchUi.Menu2InputDelegate {

    private var _runner as WorkoutRunner;

    function initialize(runner as WorkoutRunner) {
        Menu2InputDelegate.initialize();
        _runner = runner;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :resume) {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            _runner.togglePause();
        } else if (id == :save || id == :discard) {
            var save = id == :save;
            var summary = _runner.finish(save);
            // Replace menu + workout screen with a summary screen.
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            WatchUi.switchToView(new WorkoutSummaryView(summary, save),
                                 new StatusDelegate(), WatchUi.SLIDE_UP);
        }
    }

    // Back from the finish menu = resume (never lose a workout by accident).
    function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (!_runner.isComplete()) {
            _runner.togglePause();
        }
    }
}

class WorkoutSummaryView extends WatchUi.View {
    private var _s as Dictionary;
    private var _saved as Boolean;

    function initialize(summary as Dictionary, saved as Boolean) {
        View.initialize();
        _s = summary;
        _saved = saved;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        Draw.clear(dc);
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var dur = _s["durationSec"] as Number;
        Draw.text(dc, cx, h * 0.15, Graphics.FONT_SMALL, _s["name"] != null ? _s["name"] as String : "Workout", Draw.FG);
        Draw.text(dc, cx, h * 0.24, Graphics.FONT_XTINY, _saved ? "Saved - syncs to Garmin Connect" : "Discarded", _saved ? Draw.C_HRV : Draw.DIM);
        Draw.text(dc, cx, h * 0.38, Graphics.FONT_NUMBER_MEDIUM,
                  (dur / 60) + ":" + (dur % 60).format("%02d"), Draw.FG);
        Draw.text(dc, cx, h * 0.54, Graphics.FONT_SMALL,
                  "Avg HR " + Draw.fmt(_s["avgHr"], 0) + "   Max " + Draw.fmt(_s["maxHr"], 0), Draw.C_HR);
        Draw.text(dc, cx, h * 0.65, Graphics.FONT_SMALL,
                  "Avg HRV " + Draw.fmt(_s["avgRmssd"], 0) + " ms", Draw.C_HRV);
        Draw.text(dc, cx, h * 0.76, Graphics.FONT_XTINY,
                  "" + _s["phasesDone"] + "/" + _s["phasesTotal"] + " phases", Draw.DIM);
    }
}
