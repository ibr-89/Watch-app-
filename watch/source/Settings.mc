import Toybox.Application;
import Toybox.Lang;

// Typed, null-safe access to the user settings defined in
// resources/properties/properties.xml (editable in the Garmin Connect app).
(:background)
module Settings {

    function getString(key as String, def as String) as String {
        var v = read(key);
        return (v instanceof String) ? v : def;
    }

    function getNumber(key as String, def as Number) as Number {
        var v = read(key);
        if (v instanceof Number) {
            return v;
        }
        if (v instanceof Float || v instanceof String) {
            var n = v.toNumber();
            return (n != null) ? n : def;
        }
        return def;
    }

    function getBool(key as String, def as Boolean) as Boolean {
        var v = read(key);
        return (v instanceof Boolean) ? v : def;
    }

    function read(key as String) {
        try {
            return Application.Properties.getValue(key);
        } catch (e) {
            return null;
        }
    }
}
