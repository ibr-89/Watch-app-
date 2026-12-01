import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

// "Quick actions": one-tap HTTP requests from the wrist, e.g. Home Assistant
// webhooks/scripts, IFTTT, n8n, a Google Sheets Apps Script, your own API.
//
// Actions come from two places:
//   * up to 3 simple POST actions in the Garmin Connect app settings
//   * any number of full actions pushed from the companion phone app
//
// Action dictionary (phone-pushed):
//   {"name": "Lights off", "url": "https://...", "method": "POST",
//    "headers": {"X-Key": "..."}, "token": "bearer token",
//    "body": {"entity_id": "light.bedroom", "hr": "$hr"}}
// String values "$hr", "$stress", "$bb", "$spo2", "$steps", "$rmssd", "$ts"
// in the body are replaced with live values when the action runs.
module Actions {

    function all() as Array<Dictionary> {
        var list = [] as Array<Dictionary>;
        var token = Settings.getString("actionToken", "");
        for (var i = 1; i <= 3; i++) {
            var name = Settings.getString("action" + i + "Name", "");
            var url = Settings.getString("action" + i + "Url", "");
            if (url.length() > 0) {
                list.add({
                    "name" => name.length() > 0 ? name : "Action " + i,
                    "url" => url,
                    "method" => "POST",
                    "token" => token,
                    "body" => {"source" => "venu-plus", "action" => name, "hr" => "$hr", "ts" => "$ts"}
                });
            }
        }
        var pushed = Application.Storage.getValue("actions");
        if (pushed instanceof Array) {
            for (var i = 0; i < pushed.size(); i++) {
                if (pushed[i] instanceof Dictionary && pushed[i]["url"] != null) {
                    list.add(pushed[i]);
                }
            }
        }
        return list;
    }

    function openMenu() as Void {
        var list = all();
        if (list.size() == 0) {
            StatusView.show("Quick actions",
                "Add actions in Garmin Connect app settings or from the Venu Plus phone app");
            return;
        }
        var menu = new WatchUi.Menu2({:title => "Quick actions"});
        for (var i = 0; i < list.size(); i++) {
            var a = list[i];
            var m = a["method"] != null ? a["method"] : "POST";
            menu.addItem(new WatchUi.MenuItem(a["name"] != null ? a["name"] : "Action",
                m + " " + shortHost(a["url"]), i, null));
        }
        WatchUi.pushView(menu, new ActionsMenuDelegate(list), WatchUi.SLIDE_LEFT);
    }

    function shortHost(url as String) as String {
        var s = url;
        var p = s.find("://");
        if (p != null) {
            s = s.substring(p + 3, s.length());
        }
        var slash = s.find("/");
        if (slash != null) {
            s = s.substring(0, slash);
        }
        return s;
    }

    // Replace "$token" string values with live data (one level deep + nested dicts).
    function fillTemplate(body) {
        if (!(body instanceof Dictionary)) {
            return body;
        }
        var snap = HealthData.snapshot();
        var out = {};
        var keys = body.keys();
        for (var i = 0; i < keys.size(); i++) {
            var k = keys[i];
            var v = body[k];
            if (v instanceof Dictionary) {
                v = fillTemplate(v);
            } else if (v instanceof String && v.length() > 1 && v.substring(0, 1).equals("$")) {
                v = resolve(v.substring(1, v.length()), snap);
            }
            out.put(k, v);
        }
        return out;
    }

    function resolve(name as String, snap as Dictionary) {
        if (name.equals("ts")) {
            return Time.now().value();
        }
        if (name.equals("rmssd")) {
            var r = HrvMonitor.get().rmssd();
            return r != null ? r.toNumber() : null;
        }
        return snap[name];
    }

    function methodConst(m) {
        if (m instanceof String) {
            if (m.equals("GET")) { return Communications.HTTP_REQUEST_METHOD_GET; }
            if (m.equals("PUT")) { return Communications.HTTP_REQUEST_METHOD_PUT; }
            if (m.equals("DELETE")) { return Communications.HTTP_REQUEST_METHOD_DELETE; }
        }
        return Communications.HTTP_REQUEST_METHOD_POST;
    }
}

class ActionsMenuDelegate extends WatchUi.Menu2InputDelegate {

    private var _list as Array<Dictionary>;

    function initialize(list as Array<Dictionary>) {
        Menu2InputDelegate.initialize();
        _list = list;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var a = _list[item.getId() as Number];
        var status = StatusView.show(a["name"] != null ? a["name"] : "Action", "Sending...");
        new ActionRunner(a, status).run();
    }
}

class ActionRunner {

    private var _action as Dictionary;
    private var _status as StatusView;

    function initialize(action as Dictionary, status as StatusView) {
        _action = action;
        _status = status;
    }

    function run() as Void {
        var httpMethod = Actions.methodConst(_action["method"]);
        var headers = {} as Dictionary;
        var extra = _action["headers"];
        if (extra instanceof Dictionary) {
            var keys = extra.keys();
            for (var i = 0; i < keys.size(); i++) {
                headers.put(keys[i], extra[keys[i]]);
            }
        }
        var token = _action["token"];
        if (token instanceof String && token.length() > 0) {
            headers.put("Authorization", "Bearer " + token);
        }
        if (httpMethod != Communications.HTTP_REQUEST_METHOD_GET) {
            headers.put("Content-Type", Communications.REQUEST_CONTENT_TYPE_JSON);
        }
        var options = {
            :method => httpMethod,
            :headers => headers,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        if (Communications has :HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN) {
            options[:responseType] = Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN;
        }
        var body = Actions.fillTemplate(_action["body"]);
        Communications.makeWebRequest(_action["url"], body, options, method(:onResponse));
    }

    function onResponse(code as Number, data) as Void {
        if ((code >= 200 && code < 300) || code == -400) {
            var msg = "Done";
            if (data instanceof String && data.length() > 0 && data.length() < 80) {
                msg = data;
            }
            _status.setMessage(msg, true);
        } else {
            _status.setMessage(WebhookExporter.errorText(code), false);
        }
    }
}
