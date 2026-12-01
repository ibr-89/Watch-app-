import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Multi-page health dashboard.
//   page 0           overview: HR, Body Battery, stress, SpO2, steps ring
//   page 1..n        trend chart per supported metric (tap cycles 4h/12h/24h)
//   last page        live HRV from beat-to-beat intervals
// Swipe up/down to change page, top button for the main menu.
class DashboardView extends WatchUi.View {

    const RANGES = [4, 12, 24]; // hours

    private var _pages as Array<String> = [];
    private var _page as Number = 0;
    private var _rangeIdx as Number = 2;
    private var _snapshot as Dictionary = {};
    private var _series as Dictionary? = null;
    private var _seriesKey as String = "";
    private var _timer as Timer.Timer?;
    private var _hrvRunning as Boolean = false;

    function initialize() {
        View.initialize();
        _pages = ["overview"];
        for (var i = 0; i < HealthData.KINDS.size(); i++) {
            var k = HealthData.KINDS[i];
            if (HealthData.isSupported(k)) {
                _pages.add(k);
            }
        }
        _pages.add("hrv");
        var saved = Application.Storage.getValue("dashRange");
        if (saved instanceof Number && saved >= 0 && saved < RANGES.size()) {
            _rangeIdx = saved;
        }
    }

    function onShow() as Void {
        refresh();
        _timer = new Timer.Timer();
        (_timer as Timer.Timer).start(method(:onTick), 1000, true);
        syncHrv();
    }

    function onHide() as Void {
        if (_timer != null) {
            (_timer as Timer.Timer).stop();
            _timer = null;
        }
        if (_hrvRunning) {
            HrvMonitor.get().stop();
            _hrvRunning = false;
        }
    }

    private var _ticks as Number = 0;

    function onTick() as Void {
        _ticks++;
        // Overview every 5 s, charts every minute, HRV page every second.
        var page = _pages[_page];
        if (page.equals("hrv") || (page.equals("overview") && _ticks % 5 == 0) || _ticks % 60 == 0) {
            if (_ticks % 60 == 0) {
                _series = null; // force chart reload
            }
            refresh();
            WatchUi.requestUpdate();
        }
    }

    function refresh() as Void {
        _snapshot = HealthData.snapshot();
    }

    // ------------------------------------------------------------ navigation

    function currentPage() as String {
        return _pages[_page];
    }

    function nextPage(delta as Number) as Void {
        _page = (_page + delta + _pages.size()) % _pages.size();
        _series = null;
        syncHrv();
        WatchUi.requestUpdate();
    }

    function cycleRange() as Void {
        _rangeIdx = (_rangeIdx + 1) % RANGES.size();
        Application.Storage.setValue("dashRange", _rangeIdx);
        _series = null;
        WatchUi.requestUpdate();
    }

    private function syncHrv() as Void {
        var want = currentPage().equals("hrv");
        if (want && !_hrvRunning) {
            HrvMonitor.get().start();
            _hrvRunning = true;
        } else if (!want && _hrvRunning) {
            HrvMonitor.get().stop();
            _hrvRunning = false;
        }
    }

    // ------------------------------------------------------------ drawing

    function onUpdate(dc as Graphics.Dc) as Void {
        Draw.clear(dc);
        var page = currentPage();
        if (page.equals("overview")) {
            drawOverview(dc);
        } else if (page.equals("hrv")) {
            drawHrv(dc);
        } else {
            drawTrend(dc, page);
        }
        drawPageDots(dc);
    }

    private function drawOverview(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var s = _snapshot;

        // Steps progress ring
        var steps = s["steps"];
        var goal = s["stepGoal"];
        var pct = 0.0;
        if (steps != null && goal != null && goal > 0) {
            pct = steps.toFloat() / goal;
        }
        Draw.ring(dc, pct, 0x50E070, 8, 2);

        var clock = System.getClockTime();
        Draw.text(dc, cx, h * 0.13, Graphics.FONT_SMALL,
                  clock.hour.format("%02d") + ":" + clock.min.format("%02d"), Draw.FG);

        // Heart rate (hero number)
        Draw.text(dc, cx, h * 0.30, Graphics.FONT_NUMBER_HOT, Draw.fmt(s["hr"], 0), Draw.C_HR);
        var sub = "bpm";
        if (s["restHr"] != null) {
            sub = "bpm · rest " + s["restHr"];
        }
        Draw.text(dc, cx, h * 0.42, Graphics.FONT_XTINY, sub, Draw.DIM);

        // Three gauges: Body Battery, Stress, SpO2
        var gx = (w * 0.22).toNumber();
        var gw = (w * 0.56).toNumber();
        var gh = 10;
        var rows = [
            ["Body Battery", "bb", Draw.C_BB, 100.0],
            ["Stress", "stress", Draw.C_STRESS, 100.0],
            ["Pulse Ox", "spo2", Draw.C_SPO2, 100.0]
        ];
        var y = (h * 0.50).toNumber();
        var step = (h * 0.105).toNumber();
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i];
            var v = s[row[1]];
            dc.setColor(Draw.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(gx, y - 4, Graphics.FONT_XTINY, row[0], Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(Draw.FG, Graphics.COLOR_TRANSPARENT);
            dc.drawText(gx + gw, y - 4, Graphics.FONT_XTINY, Draw.fmt(v, 0) + (row[1].equals("spo2") ? "%" : ""),
                        Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            Draw.bar(dc, gx, y + 12, gw, gh, v == null ? 0.0 : v.toFloat() / row[3], row[2]);
            y += step;
        }

        // Footer: steps + respiration
        var foot = Draw.fmt(steps, 0) + " steps";
        if (s["resp"] != null) {
            foot += " · " + s["resp"] + " brpm";
        }
        Draw.text(dc, cx, h * 0.84, Graphics.FONT_XTINY, foot, Draw.FG);
    }

    private function drawTrend(dc as Graphics.Dc, kind as String) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var hours = RANGES[_rangeIdx];
        var key = kind + hours;
        if (_series == null || !_seriesKey.equals(key)) {
            _series = HealthData.series(kind, hours * 3600, 60);
            _seriesKey = key;
        }
        var series = _series as Dictionary;
        var color = Draw.colorFor(kind);

        Draw.text(dc, w / 2, h * 0.12, Graphics.FONT_SMALL, Draw.titleFor(kind), color);
        Draw.text(dc, w / 2, h * 0.20, Graphics.FONT_XTINY, "last " + hours + "h  · tap to change", Draw.DIM);

        var now = HealthData.latest(kind);
        Draw.text(dc, w / 2, h * 0.31, Graphics.FONT_NUMBER_MEDIUM,
                  Draw.fmt(now, kind.equals("temp") ? 1 : 0), Draw.FG);

        var fixedMin = null;
        var fixedMax = null;
        if (kind.equals("bb") || kind.equals("stress")) {
            fixedMin = 0;
            fixedMax = 100;
        }
        var cx = (w * 0.12).toNumber();
        var cw = (w * 0.76).toNumber();
        Draw.chart(dc, cx, (h * 0.42).toNumber(), cw, (h * 0.28).toNumber(),
                   series, fixedMin, fixedMax, color);

        var st = HealthData.stats(series["v"] as Array);
        if (st != null) {
            var dec = kind.equals("temp") ? 1 : 0;
            Draw.text(dc, w / 2, h * 0.84, Graphics.FONT_XTINY,
                      "min " + Draw.fmt(st["min"], dec) + "  avg " + Draw.fmt(st["avg"], dec) +
                      "  max " + Draw.fmt(st["max"], dec), Draw.FG);
        }
    }

    private function drawHrv(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var hrv = HrvMonitor.get();
        var rmssd = hrv.rmssd();
        var n = hrv.sampleCount();

        Draw.text(dc, w / 2, h * 0.12, Graphics.FONT_SMALL, "Live HRV", Draw.C_HRV);

        if (rmssd == null) {
            Draw.text(dc, w / 2, h * 0.42, Graphics.FONT_SMALL, "Measuring...", Draw.FG);
            Draw.text(dc, w / 2, h * 0.54, Graphics.FONT_XTINY, "" + n + " / 10 beats", Draw.DIM);
            Draw.text(dc, w / 2, h * 0.66, Graphics.FONT_XTINY, "Sit still, watch snug", Draw.DIM);
            return;
        }

        var ready = hrv.readiness();
        Draw.ring(dc, ready == null ? 0.0 : ready / 100.0, Draw.C_HRV, 10, 2);
        Draw.text(dc, w / 2, h * 0.32, Graphics.FONT_NUMBER_HOT, Draw.fmt(rmssd, 0), Draw.FG);
        Draw.text(dc, w / 2, h * 0.44, Graphics.FONT_XTINY, "RMSSD ms", Draw.DIM);

        Draw.text(dc, w / 2, h * 0.55, Graphics.FONT_SMALL,
                  "SDNN " + Draw.fmt(hrv.sdnn(), 0) + "   HRV score " + Draw.fmt(ready, 0), Draw.FG);

        // R-R tachogram of the window
        var rr = hrv.intervals();
        var t = [];
        for (var i = 0; i < rr.size(); i++) {
            t.add(i);
        }
        var gx = (w * 0.18).toNumber();
        var gw = (w * 0.64).toNumber();
        var gy = (h * 0.64).toNumber();
        var gh = (h * 0.14).toNumber();
        if (rr.size() > 1) {
            var st = HealthData.stats(rr);
            var mn = (st["min"] as Number).toFloat() - 5;
            var mx = (st["max"] as Number).toFloat() + 5;
            dc.setColor(Draw.C_HRV, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(2);
            for (var i = 1; i < rr.size(); i++) {
                var x0 = gx + (gw * (i - 1)) / (rr.size() - 1);
                var x1 = gx + (gw * i) / (rr.size() - 1);
                var y0 = gy + gh - ((rr[i - 1] - mn) / (mx - mn) * gh).toNumber();
                var y1 = gy + gh - ((rr[i] - mn) / (mx - mn) * gh).toNumber();
                dc.drawLine(x0, y0, x1, y1);
            }
            dc.setPenWidth(1);
        }
        var art = (hrv.artifactRate() * 100).toNumber();
        Draw.text(dc, w / 2, h * 0.87, Graphics.FONT_XTINY,
                  "" + n + " beats · " + art + "% artifacts" + (art > 20 ? " (poor signal)" : ""), Draw.DIM);
    }

    private function drawPageDots(dc as Graphics.Dc) as Void {
        var n = _pages.size();
        var x = dc.getWidth() - 18;
        var cy = dc.getHeight() / 2;
        var gap = 12;
        var y0 = cy - ((n - 1) * gap) / 2;
        for (var i = 0; i < n; i++) {
            dc.setColor(i == _page ? Draw.FG : Draw.GRID, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y0 + i * gap, i == _page ? 4 : 3);
        }
    }
}

class DashboardDelegate extends WatchUi.BehaviorDelegate {

    private var _view as DashboardView;

    function initialize(view as DashboardView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function view() as DashboardView? {
        return _view;
    }

    function onNextPage() as Boolean {
        var v = view();
        if (v != null) { v.nextPage(1); }
        return true;
    }

    function onPreviousPage() as Boolean {
        var v = view();
        if (v != null) { v.nextPage(-1); }
        return true;
    }

    // Screen tap: change chart range on trend pages, reset on HRV page,
    // open the menu on the overview page.
    function onTap(evt as WatchUi.ClickEvent) as Boolean {
        var v = view();
        if (v == null) {
            return false;
        }
        var page = v.currentPage();
        if (page.equals("overview")) {
            MainMenu.open();
        } else if (page.equals("hrv")) {
            HrvMonitor.get().reset();
            WatchUi.requestUpdate();
        } else {
            v.cycleRange();
        }
        return true;
    }

    // Top (start) button.
    function onSelect() as Boolean {
        MainMenu.open();
        return true;
    }

    function onMenu() as Boolean {
        MainMenu.open();
        return true;
    }
}
