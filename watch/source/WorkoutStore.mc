import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

// Workout definitions. Format (also used by the phone app, see docs/PROTOCOL.md):
// {
//   "name": "Tabata",
//   "sport": 10, "subSport": 26,          // FIT sport / sub-sport numbers
//   "gps": false,                         // record GPS track
//   "warmup": 120, "cooldown": 120,       // seconds, 0 = none
//   "rounds": 8,                          // repeat the step block
//   "steps": [ {"name": "Work", "sec": 20, "kind": "work"},
//              {"name": "Rest", "sec": 10, "kind": "rest"} ],
//   "hrHigh": 0, "hrLow": 0               // optional per-workout HR alerts
// }
// A step with "sec": 0 is open-ended: it lasts until you tap (e.g. a strength set).
// Kinds: warmup, work, rest, cooldown, breathe.
module WorkoutStore {

    // FIT sport / sub-sport numbers (subset)
    const SPORT_GENERIC = 0;
    const SPORT_RUNNING = 1;
    const SPORT_CYCLING = 2;
    const SPORT_TRAINING = 10;
    const SUB_STRENGTH = 20;
    const SUB_CARDIO = 26;

    function all() as Array<Dictionary> {
        var stored = Application.Storage.getValue("workouts");
        if (stored instanceof Array && stored.size() > 0) {
            return stored as Array<Dictionary>;
        }
        return defaults();
    }

    function replaceAll(list as Array) as Void {
        var clean = [];
        for (var i = 0; i < list.size(); i++) {
            if (list[i] instanceof Dictionary && list[i]["steps"] instanceof Array) {
                clean.add(list[i]);
            }
        }
        Application.Storage.setValue("workouts", clean);
    }

    function defaults() as Array<Dictionary> {
        return [
            {
                "name" => "Tabata", "sport" => SPORT_TRAINING, "subSport" => SUB_CARDIO,
                "warmup" => 120, "cooldown" => 120, "rounds" => 8,
                "steps" => [
                    {"name" => "Work", "sec" => 20, "kind" => "work"},
                    {"name" => "Rest", "sec" => 10, "kind" => "rest"}
                ]
            },
            {
                "name" => "4x4 intervals", "sport" => SPORT_TRAINING, "subSport" => SUB_CARDIO,
                "warmup" => 600, "cooldown" => 300, "rounds" => 4,
                "steps" => [
                    {"name" => "Hard (85-95%)", "sec" => 240, "kind" => "work"},
                    {"name" => "Easy", "sec" => 180, "kind" => "rest"}
                ]
            },
            {
                "name" => "Strength 5x5", "sport" => SPORT_TRAINING, "subSport" => SUB_STRENGTH,
                "warmup" => 0, "cooldown" => 0, "rounds" => 5,
                "steps" => [
                    {"name" => "Set - tap when done", "sec" => 0, "kind" => "work"},
                    {"name" => "Rest", "sec" => 120, "kind" => "rest"}
                ]
            },
            {
                "name" => "EMOM 12", "sport" => SPORT_TRAINING, "subSport" => SUB_CARDIO,
                "warmup" => 0, "cooldown" => 0, "rounds" => 12,
                "steps" => [
                    {"name" => "Every minute", "sec" => 60, "kind" => "work"}
                ]
            },
            {
                "name" => "Box breathing 5'", "sport" => SPORT_GENERIC, "subSport" => 0,
                "warmup" => 0, "cooldown" => 0, "rounds" => 19,
                "steps" => [
                    {"name" => "Inhale", "sec" => 4, "kind" => "breathe"},
                    {"name" => "Hold", "sec" => 4, "kind" => "breathe"},
                    {"name" => "Exhale", "sec" => 4, "kind" => "breathe"},
                    {"name" => "Hold", "sec" => 4, "kind" => "breathe"}
                ]
            }
        ];
    }

    // Flatten a definition into a linear list of phases:
    // [{"name", "sec", "kind", "round", "rounds"}]
    function expand(w as Dictionary) as Array<Dictionary> {
        var phases = [] as Array<Dictionary>;
        var rounds = num(w["rounds"], 1);
        if (rounds < 1) { rounds = 1; }
        var steps = w["steps"] as Array;

        var warm = num(w["warmup"], 0);
        if (warm > 0) {
            phases.add({"name" => "Warm up", "sec" => warm, "kind" => "warmup", "round" => 0, "rounds" => rounds});
        }
        for (var r = 1; r <= rounds; r++) {
            for (var s = 0; s < steps.size(); s++) {
                var st = steps[s] as Dictionary;
                var kind = st["kind"] != null ? st["kind"] : "work";
                // Skip a trailing rest after the final round.
                if (r == rounds && s == steps.size() - 1 && kind.equals("rest") && steps.size() > 1) {
                    continue;
                }
                phases.add({
                    "name" => st["name"] != null ? st["name"] : "Step",
                    "sec" => num(st["sec"], 0),
                    "kind" => kind,
                    "round" => r,
                    "rounds" => rounds
                });
            }
        }
        var cool = num(w["cooldown"], 0);
        if (cool > 0) {
            phases.add({"name" => "Cool down", "sec" => cool, "kind" => "cooldown", "round" => 0, "rounds" => rounds});
        }
        return phases;
    }

    function totalSeconds(w as Dictionary) as Number {
        var phases = expand(w);
        var t = 0;
        for (var i = 0; i < phases.size(); i++) {
            t += phases[i]["sec"] as Number;
        }
        return t;
    }

    function num(v, def as Number) as Number {
        if (v instanceof Number) { return v; }
        if (v instanceof Float || v instanceof Long) { return v.toNumber(); }
        return def;
    }
}

module WorkoutMenu {
    function open() as Void {
        var list = WorkoutStore.all();
        var menu = new WatchUi.Menu2({:title => "Workouts"});
        for (var i = 0; i < list.size(); i++) {
            var w = list[i];
            var total = WorkoutStore.totalSeconds(w);
            var sub = "" + WorkoutStore.num(w["rounds"], 1) + " rounds";
            if (total > 0) {
                sub += " · ~" + ((total + 59) / 60) + " min";
            }
            menu.addItem(new WatchUi.MenuItem(w["name"] != null ? w["name"] : "Workout", sub, i, null));
        }
        WatchUi.pushView(menu, new WorkoutMenuDelegate(list), WatchUi.SLIDE_LEFT);
    }
}

class WorkoutMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _list as Array<Dictionary>;

    function initialize(list as Array<Dictionary>) {
        Menu2InputDelegate.initialize();
        _list = list;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var w = _list[item.getId() as Number];
        var runner = new WorkoutRunner(w);
        var view = new WorkoutView(runner);
        WatchUi.pushView(view, new WorkoutDelegate(runner), WatchUi.SLIDE_UP);
        runner.start();
    }
}
