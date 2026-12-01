import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.Time.Gregorian;

// Shared drawing helpers. All layout is relative to the screen size so the
// same code works on Venu 3 (454x454) and Venu 3S (390x390).
module Draw {

    const BG = Graphics.COLOR_BLACK;
    const FG = Graphics.COLOR_WHITE;
    const DIM = 0x8A8F98;
    const GRID = 0x2A2F38;

    const C_HR = 0xFF4060;
    const C_STRESS = 0xFFA020;
    const C_BB = 0x30A0FF;
    const C_SPO2 = 0x40E0D0;
    const C_TEMP = 0xC080FF;
    const C_HRV = 0x50E070;

    function colorFor(kind as String) as Number {
        if (kind.equals("hr")) { return C_HR; }
        if (kind.equals("stress")) { return C_STRESS; }
        if (kind.equals("bb")) { return C_BB; }
        if (kind.equals("spo2")) { return C_SPO2; }
        if (kind.equals("temp")) { return C_TEMP; }
        return C_HRV;
    }

    function titleFor(kind as String) as String {
        if (kind.equals("hr")) { return "Heart rate"; }
        if (kind.equals("stress")) { return "Stress"; }
        if (kind.equals("bb")) { return "Body Battery"; }
        if (kind.equals("spo2")) { return "Pulse Ox"; }
        if (kind.equals("temp")) { return "Temperature"; }
        return kind;
    }

    function unitFor(kind as String) as String {
        if (kind.equals("hr")) { return "bpm"; }
        if (kind.equals("spo2")) { return "%"; }
        if (kind.equals("temp")) { return "°C"; }
        return "";
    }

    function clear(dc as Graphics.Dc) as Void {
        dc.setColor(FG, BG);
        dc.clear();
    }

    function text(dc as Graphics.Dc, x as Numeric, y as Numeric, font, s as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, s, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function fmt(v, decimals as Number) as String {
        if (v == null) {
            return "--";
        }
        if (decimals == 0) {
            return v.toNumber().toString();
        }
        return v.toFloat().format("%." + decimals + "f");
    }

    function clockTime(epoch as Number) as String {
        var info = Gregorian.info(new Time.Moment(epoch), Time.FORMAT_SHORT);
        return info.hour.format("%02d") + ":" + info.min.format("%02d");
    }

    // Progress ring around the screen edge. pct in 0..1.
    function ring(dc as Graphics.Dc, pct as Float, color as Number, width as Number, inset as Number) as Void {
        var cx = dc.getWidth() / 2;
        var cy = dc.getHeight() / 2;
        var r = cx - inset - width / 2;
        dc.setPenWidth(width);
        dc.setColor(GRID, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        if (pct > 0) {
            if (pct > 1.0) { pct = 1.0; }
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            var end = 90 - (pct * 360).toNumber();
            if (pct >= 0.999) {
                dc.drawCircle(cx, cy, r);
            } else {
                dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 90, end);
            }
        }
        dc.setPenWidth(1);
    }

    // Small horizontal gauge used for 0-100 metrics on the overview page.
    function bar(dc as Graphics.Dc, x as Number, y as Number, w as Number, h as Number,
                 pct as Float, color as Number) as Void {
        dc.setColor(GRID, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, w, h, h / 2);
        if (pct > 0) {
            if (pct > 1.0) { pct = 1.0; }
            var fw = (w * pct).toNumber();
            if (fw < h) { fw = h; }
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, y, fw, h, h / 2);
        }
    }

    // Line chart of a HealthData.series() result inside the given box.
    // Fixed min/max (e.g. 0-100 for Body Battery) keep charts comparable;
    // pass null to auto-scale.
    function chart(dc as Graphics.Dc, x as Number, y as Number, w as Number, h as Number,
                   series as Dictionary, fixedMin, fixedMax, color as Number) as Void {
        var t = series["t"] as Array;
        var v = series["v"] as Array;

        // grid
        dc.setPenWidth(1);
        dc.setColor(GRID, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i <= 4; i++) {
            var gy = y + (h * i) / 4;
            dc.drawLine(x, gy, x + w, gy);
        }

        if (v.size() < 2) {
            text(dc, x + w / 2, y + h / 2, Graphics.FONT_XTINY, "Not enough data yet", DIM);
            return;
        }

        var st = HealthData.stats(v);
        var mn = (fixedMin != null) ? fixedMin.toFloat() : (st["min"] as Numeric).toFloat();
        var mx = (fixedMax != null) ? fixedMax.toFloat() : (st["max"] as Numeric).toFloat();
        if (fixedMin == null) {
            var pad = (mx - mn) * 0.1 + 1;
            mn -= pad;
            mx += pad;
        }
        if (mx <= mn) { mx = mn + 1; }

        var t0 = (t[0] as Number).toFloat();
        var t1 = (t[t.size() - 1] as Number).toFloat();
        if (t1 <= t0) { t1 = t0 + 1; }

        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        var px = null;
        var py = null;
        for (var i = 0; i < v.size(); i++) {
            var cx = x + ((t[i] - t0) / (t1 - t0) * w).toNumber();
            var cy = y + h - (((v[i] - mn) / (mx - mn)) * h).toNumber();
            if (px != null) {
                // Break the line across gaps > 3 buckets (watch off-wrist etc.)
                var gap = (t[i] - t[i - 1]).toFloat() / ((t1 - t0) / v.size());
                if (gap < 3.0) {
                    dc.drawLine(px, py, cx, cy);
                }
            }
            px = cx;
            py = cy;
        }
        dc.setPenWidth(1);

        // axis labels
        dc.setColor(DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y + h + 4, Graphics.FONT_XTINY, clockTime(t0.toNumber()), Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(x + w, y + h + 4, Graphics.FONT_XTINY, clockTime(t1.toNumber()), Graphics.TEXT_JUSTIFY_RIGHT);
    }
}
