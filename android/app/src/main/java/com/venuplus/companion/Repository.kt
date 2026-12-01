package com.venuplus.companion

import android.content.Context
import com.venuplus.companion.Json.objects
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.TreeMap

/**
 * Local store for everything received from the watch plus the workout and
 * action definitions edited on the phone. Plain JSON files so data is easy to
 * inspect and export; no database needed at this scale.
 */
class Repository(context: Context) {

    companion object {
        val KINDS = listOf("hr", "stress", "bb", "spo2", "temp")
        const val RETENTION_DAYS = 90L
    }

    private val dir = context.filesDir
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    /** kind -> (epochSec -> value), sorted. */
    private val series: MutableMap<String, TreeMap<Long, Double>> = mutableMapOf()
    var latest: JSONObject = JSONObject(); private set
    var workoutHistory: JSONArray = JSONArray(); private set
    var workouts: JSONArray = JSONArray(); private set
    var actions: JSONArray = JSONArray(); private set

    /** Bumped on every change so Compose can recompose. */
    private val _version = MutableStateFlow(0)
    val version: StateFlow<Int> = _version

    init {
        load()
    }

    // ------------------------------------------------------------ settings

    var webhookUrl: String
        get() = prefs.getString("webhookUrl", "") ?: ""
        set(v) = prefs.edit().putString("webhookUrl", v.trim()).apply()
    var webhookToken: String
        get() = prefs.getString("webhookToken", "") ?: ""
        set(v) = prefs.edit().putString("webhookToken", v.trim()).apply()
    var autoForward: Boolean
        get() = prefs.getBoolean("autoForward", false)
        set(v) = prefs.edit().putBoolean("autoForward", v).apply()

    // ------------------------------------------------------------ ingest

    /** Handle one decoded message from the watch. Returns its type. */
    fun ingest(msg: JSONObject): String {
        val type = msg.optString("type")
        when (type) {
            "health" -> ingestHealth(msg)
            "workout" -> {
                msg.remove("type")
                workoutHistory.put(msg)
                save("workout_history.json", workoutHistory)
            }
        }
        bump()
        return type
    }

    private fun ingestHealth(msg: JSONObject) {
        msg.optJSONObject("now")?.let { latest = it }
        val s = msg.optJSONObject("series") ?: JSONObject()
        for (kind in s.keys()) {
            val o = s.optJSONObject(kind) ?: continue
            val t = o.optJSONArray("t") ?: continue
            val v = o.optJSONArray("v") ?: continue
            val map = series.getOrPut(kind) { TreeMap() }
            for (i in 0 until minOf(t.length(), v.length())) {
                map[t.getLong(i)] = v.getDouble(i) // same timestamp = dedupe
            }
        }
        prune()
        save("latest.json", latest)
        save("series.json", seriesJson())
    }

    private fun prune() {
        val cutoff = System.currentTimeMillis() / 1000 - RETENTION_DAYS * 86400
        series.values.forEach { it.headMap(cutoff).clear() }
    }

    // ------------------------------------------------------------ queries

    fun series(kind: String, sinceSec: Long): List<Pair<Long, Double>> =
        series[kind]?.tailMap(sinceSec)?.map { it.key to it.value } ?: emptyList()

    fun allSeries(): Map<String, Map<Long, Double>> = series

    // ------------------------------------------------------------ definitions

    fun setWorkouts(list: JSONArray) {
        workouts = list
        save("workouts.json", list)
        bump()
    }

    fun setActions(list: JSONArray) {
        actions = list
        save("actions.json", list)
        bump()
    }

    // ------------------------------------------------------------ persistence

    private fun load() {
        latest = read("latest.json")?.let { JSONObject(it) } ?: JSONObject()
        workoutHistory = read("workout_history.json")?.let { JSONArray(it) } ?: JSONArray()
        workouts = read("workouts.json")?.let { JSONArray(it) } ?: Defaults.workouts()
        actions = read("actions.json")?.let { JSONArray(it) } ?: JSONArray()
        read("series.json")?.let { raw ->
            val o = JSONObject(raw)
            for (kind in o.keys()) {
                val arr = o.getJSONArray(kind)
                val map = TreeMap<Long, Double>()
                arr.objects().forEach { map[it.getLong("t")] = it.getDouble("v") }
                series[kind] = map
            }
        }
    }

    private fun seriesJson(): JSONObject = JSONObject().apply {
        series.forEach { (kind, map) ->
            put(kind, JSONArray().apply {
                map.forEach { (t, v) -> put(JSONObject().put("t", t).put("v", v)) }
            })
        }
    }

    private fun read(name: String): String? =
        File(dir, name).takeIf { it.exists() }?.readText()

    private fun save(name: String, data: Any) {
        val tmp = File(dir, "$name.tmp")
        tmp.writeText(data.toString())
        tmp.renameTo(File(dir, name))
    }

    private fun bump() {
        _version.value = _version.value + 1
    }
}

/** Same defaults as the watch (watch/source/WorkoutStore.mc). */
object Defaults {
    fun workouts(): JSONArray = JSONArray(
        """
        [
          {"name":"Tabata","sport":10,"subSport":26,"warmup":120,"cooldown":120,"rounds":8,
           "steps":[{"name":"Work","sec":20,"kind":"work"},{"name":"Rest","sec":10,"kind":"rest"}]},
          {"name":"4x4 intervals","sport":10,"subSport":26,"warmup":600,"cooldown":300,"rounds":4,
           "steps":[{"name":"Hard (85-95%)","sec":240,"kind":"work"},{"name":"Easy","sec":180,"kind":"rest"}]},
          {"name":"Strength 5x5","sport":10,"subSport":20,"warmup":0,"cooldown":0,"rounds":5,
           "steps":[{"name":"Set - tap when done","sec":0,"kind":"work"},{"name":"Rest","sec":120,"kind":"rest"}]},
          {"name":"EMOM 12","sport":10,"subSport":26,"warmup":0,"cooldown":0,"rounds":12,
           "steps":[{"name":"Every minute","sec":60,"kind":"work"}]},
          {"name":"Box breathing 5'","sport":0,"subSport":0,"warmup":0,"cooldown":0,"rounds":19,
           "steps":[{"name":"Inhale","sec":4,"kind":"breathe"},{"name":"Hold","sec":4,"kind":"breathe"},
                    {"name":"Exhale","sec":4,"kind":"breathe"},{"name":"Hold","sec":4,"kind":"breathe"}]}
        ]
        """.trimIndent()
    )
}
