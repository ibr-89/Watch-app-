import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

// Entry point. Annotated (:background) because the background export service
// is created from this class; foreground-only classes are only referenced from
// methods that never run in the background process.
(:background)
class VenuPlusApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
    }

    function onStop(state as Dictionary?) as Void {
    }

    // ---------------------------------------------------------------- foreground

    function getInitialView() {
        Communications.registerForPhoneAppMessages(method(:onPhoneMessage));
        scheduleBackgroundExport();
        var view = new DashboardView();
        return [view, new DashboardDelegate(view)];
    }

    // Called by Garmin Connect when the user changes settings on the phone.
    function onSettingsChanged() as Void {
        scheduleBackgroundExport();
        WatchUi.requestUpdate();
    }

    // Messages pushed from the Venu Plus companion app (see docs/PROTOCOL.md).
    function onPhoneMessage(msg) as Void {
        PhoneLink.handle(msg.data);
    }

    function scheduleBackgroundExport() as Void {
        if (!(Toybox has :Background)) {
            return;
        }
        var enabled = Settings.getBool("exportEnabled", false);
        var url = Settings.getString("webhookUrl", "");
        if (enabled && url.length() > 0) {
            var minutes = Settings.getNumber("exportIntervalMin", 30);
            if (minutes < 5) {
                minutes = 5; // Connect IQ minimum for temporal events
            }
            Background.registerForTemporalEvent(new Time.Duration(minutes * 60));
        } else {
            Background.deleteTemporalEvent();
        }
    }

    // ---------------------------------------------------------------- background

    function getServiceDelegate() {
        return [new ExportServiceDelegate()];
    }

    // Result of a background export: stored so the UI can show sync status.
    function onBackgroundData(data) as Void {
        if (data instanceof Dictionary) {
            Application.Storage.setValue("lastExport", data);
        }
        WatchUi.requestUpdate();
    }
}

function getVenuPlusApp() as VenuPlusApp {
    return Application.getApp() as VenuPlusApp;
}
