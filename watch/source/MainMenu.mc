import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

module MainMenu {

    function open() as Void {
        var menu = new WatchUi.Menu2({:title => "Venu Plus"});
        menu.addItem(new WatchUi.MenuItem("Workouts",
            "" + WorkoutStore.all().size() + " saved", :workouts, null));
        menu.addItem(new WatchUi.MenuItem("Quick actions",
            "" + Actions.all().size() + " configured", :actions, null));
        menu.addItem(new WatchUi.MenuItem("Send to phone",
            "Health data, last 24h", :phone, null));
        menu.addItem(new WatchUi.MenuItem("Export to webhook",
            lastExportText(), :webhook, null));
        WatchUi.pushView(menu, new MainMenuDelegate(), WatchUi.SLIDE_UP);
    }

    function lastExportText() as String {
        var last = Application.Storage.getValue("lastExport");
        if (!(last instanceof Dictionary)) {
            return Settings.getString("webhookUrl", "").length() > 0 ? "Never sent" : "Set URL in settings";
        }
        var ts = last["ts"];
        var ok = last["ok"];
        var when = (ts instanceof Number) ? Draw.clockTime(ts) : "?";
        return (ok == true ? "OK " : "Failed ") + when;
    }
}

class MainMenuDelegate extends WatchUi.Menu2InputDelegate {

    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :workouts) {
            WorkoutMenu.open();
        } else if (id == :actions) {
            Actions.openMenu();
        } else if (id == :phone) {
            var status = StatusView.show("Phone sync", "Sending...");
            PhoneLink.sendHealth(24, status);
        } else if (id == :webhook) {
            if (Settings.getString("webhookUrl", "").length() == 0) {
                StatusView.show("Webhook", "Set a webhook URL in the Garmin Connect app settings for Venu Plus");
                return;
            }
            var status = StatusView.show("Webhook", "Exporting...");
            new WebhookExporter(status).send(24 * 3600);
        }
    }
}

// Simple full-screen message used for async results (web requests, syncs).
// Callers keep the returned instance and call setMessage() later.
class StatusView extends WatchUi.View {

    private var _title as String;
    private var _message as String;
    private var _color as Number = Draw.FG;

    static function show(title as String, message as String) as StatusView {
        var v = new StatusView(title, message);
        WatchUi.pushView(v, new StatusDelegate(), WatchUi.SLIDE_LEFT);
        return v;
    }

    function initialize(title as String, message as String) {
        View.initialize();
        _title = title;
        _message = message;
    }

    function setMessage(message as String, ok as Boolean?) as Void {
        _message = message;
        _color = ok == null ? Draw.FG : (ok ? Draw.C_HRV : Draw.C_HR);
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        Draw.clear(dc);
        var w = dc.getWidth();
        var h = dc.getHeight();
        Draw.text(dc, w / 2, h * 0.22, Graphics.FONT_SMALL, _title, Draw.DIM);
        // Wrap long messages to the round screen.
        var body = _message;
        if (WatchUi has :fitTextToArea) {
            body = WatchUi.fitTextToArea(_message, Graphics.FONT_SMALL, (w * 0.78).toNumber(),
                                         (h * 0.5).toNumber(), true);
        }
        dc.setColor(_color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h / 2 + h * 0.05, Graphics.FONT_SMALL, body,
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class StatusDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onSelect() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
