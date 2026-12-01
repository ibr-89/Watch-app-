import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

// Builds the "health" payload described in docs/PROTOCOL.md. The same
// structure is POSTed to the user's webhook and transmitted to the phone app.
(:background)
module Exporter {

    const SERIES_KINDS = ["hr", "stress", "bb", "spo2", "temp"];

    function buildPayload(seconds as Number, maxPoints as Number) as Dictionary {
        var series = {};
        for (var i = 0; i < SERIES_KINDS.size(); i++) {
            var k = SERIES_KINDS[i];
            var s = HealthData.series(k, seconds, maxPoints);
            if ((s["v"] as Array).size() > 0) {
                series.put(k, s);
            }
        }
        var settings = System.getDeviceSettings();
        return {
            "type" => "health",
            "v" => 1,
            "sent" => Time.now().value(),
            "periodSec" => seconds,
            "device" => (settings has :partNumber) ? settings.partNumber : "venu3",
            "now" => HealthData.snapshot(),
            "series" => series
        };
    }
}

// POSTs a health payload to the configured webhook.
// `target` is either a StatusView (foreground) or a Method(code, ok) (background).
(:background)
class WebhookExporter {

    private var _target;

    function initialize(target) {
        _target = target;
    }

    function send(seconds as Number) as Void {
        var url = Settings.getString("webhookUrl", "");
        if (url.length() == 0) {
            finish(-1, false, "No webhook URL");
            return;
        }
        var headers = {"Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON};
        var token = Settings.getString("webhookToken", "");
        if (token.length() > 0) {
            headers.put("Authorization", "Bearer " + token);
        }
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => headers,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        if (Communications has :HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN) {
            // Most webhooks (Home Assistant, n8n, Zapier...) reply with text.
            options[:responseType] = Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN;
        }
        // Keep the background payload small; foreground can afford more points.
        var points = (_target instanceof Lang.Method) ? 48 : 144;
        var payload = Exporter.buildPayload(seconds, points);
        Communications.makeWebRequest(url, payload, options, method(:onResponse));
    }

    function onResponse(code as Number, data) as Void {
        var ok = code >= 200 && code < 300;
        if (code == -400) {
            // The request reached the server but its reply body wasn't the type
            // Connect IQ expected. The data was delivered, so count it as success.
            finish(code, true, "Sent (reply not parsed)");
            return;
        }
        finish(code, ok, ok ? "Sent (HTTP " + code + ")" : errorText(code));
    }

    private function finish(code as Number, ok as Boolean, text as String) as Void {
        if (_target instanceof Lang.Method) {
            (_target as Lang.Method).invoke(code, ok);
        } else if (_target != null) {
            _target.setMessage(text, ok);
            Application.Storage.setValue("lastExport",
                {"ts" => Time.now().value(), "code" => code, "ok" => ok, "via" => "fg"});
        }
    }

    static function errorText(code as Number) as String {
        if (code == -104) { return "Phone not connected"; }
        if (code == -300) { return "Request timed out"; }
        if (code == -401) { return "Bad response from server"; }
        if (code == -402 || code == -403) { return "Response too large"; }
        if (code == 401 || code == 403) { return "Unauthorized (HTTP " + code + ") - check token"; }
        if (code == 404) { return "URL not found (404)"; }
        return "Failed (code " + code + ")";
    }
}

// Runs in the background process on the schedule set in VenuPlusApp.
(:background)
class ExportServiceDelegate extends System.ServiceDelegate {

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        var minutes = Settings.getNumber("exportIntervalMin", 30);
        if (minutes < 5) {
            minutes = 5;
        }
        // Small overlap so no samples are lost between runs; receivers dedupe by timestamp.
        new WebhookExporter(method(:onDone)).send((minutes + 5) * 60);
    }

    function onDone(code as Number, ok as Boolean) as Void {
        Background.exit({"ts" => Time.now().value(), "code" => code, "ok" => ok, "via" => "bg"});
    }
}
