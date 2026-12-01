import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

// Two-way messaging with the Venu Plus companion app over the Connect IQ
// bridge in Garmin Connect Mobile. Message formats: docs/PROTOCOL.md.
module PhoneLink {

    // Phone -> watch
    function handle(data) as Void {
        if (!(data instanceof Dictionary)) {
            return;
        }
        var cmd = data["cmd"];
        if (cmd == null) {
            return;
        }
        if (cmd.equals("setWorkouts")) {
            var list = data["workouts"];
            if (list instanceof Array) {
                WorkoutStore.replaceAll(list);
                ack(cmd, list.size());
            }
        } else if (cmd.equals("setActions")) {
            var list = data["actions"];
            if (list instanceof Array) {
                Application.Storage.setValue("actions", list);
                ack(cmd, list.size());
            }
        } else if (cmd.equals("requestSync")) {
            var hours = data["hours"];
            sendHealth((hours instanceof Number) ? hours : 24, null);
        } else if (cmd.equals("ping")) {
            send({"type" => "pong", "ts" => Time.now().value()}, null);
        }
        WatchUi.requestUpdate();
    }

    function ack(cmd as String, count as Number) as Void {
        send({"type" => "ack", "cmd" => cmd, "count" => count}, null);
    }

    // Watch -> phone
    function sendHealth(hours as Number, status as StatusView?) as Void {
        if (hours < 1) { hours = 1; }
        if (hours > 48) { hours = 48; }
        // ~10 min buckets for 24h keeps the message well under the BLE limit.
        var payload = Exporter.buildPayload(hours * 3600, 144);
        send(payload, status);
    }

    function sendWorkoutSummary(summary as Dictionary) as Void {
        summary.put("type", "workout");
        send(summary, null);
    }

    function send(payload as Dictionary, status as StatusView?) as Void {
        try {
            Communications.transmit(payload, null, new PhoneSendListener(status));
        } catch (e) {
            if (status != null) {
                status.setMessage("Phone link unavailable", false);
            }
        }
    }
}

class PhoneSendListener extends Communications.ConnectionListener {

    private var _status as StatusView?;

    function initialize(status as StatusView?) {
        ConnectionListener.initialize();
        _status = status;
    }

    function onComplete() as Void {
        if (_status != null) {
            (_status as StatusView).setMessage("Sent to phone", true);
        }
    }

    function onError() as Void {
        if (_status != null) {
            (_status as StatusView).setMessage(
                "Not delivered. Is the Venu Plus phone app installed and Garmin Connect running?", false);
        }
    }
}
