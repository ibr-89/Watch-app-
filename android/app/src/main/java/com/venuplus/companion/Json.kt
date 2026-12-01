package com.venuplus.companion

import org.json.JSONArray
import org.json.JSONObject

/**
 * Converts between the Java collections produced/consumed by the Connect IQ
 * SDK (HashMap, ArrayList, Integer, Float, ...) and org.json objects.
 */
object Json {

    /** SDK message object -> JSONObject / JSONArray / primitive. */
    fun fromCiq(value: Any?): Any? = when (value) {
        null -> JSONObject.NULL
        is Map<*, *> -> JSONObject().apply {
            value.forEach { (k, v) -> put(k.toString(), fromCiq(v)) }
        }
        is List<*> -> JSONArray().apply { value.forEach { put(fromCiq(it)) } }
        is Float -> value.toDouble()
        else -> value
    }

    /** JSONObject / JSONArray / primitive -> collections the SDK can serialize. */
    fun toCiq(value: Any?): Any? = when (value) {
        null, JSONObject.NULL -> null
        is JSONObject -> HashMap<String, Any?>().apply {
            value.keys().forEach { k -> put(k, toCiq(value.get(k))) }
        }
        is JSONArray -> ArrayList<Any?>().apply {
            for (i in 0 until value.length()) add(toCiq(value.get(i)))
        }
        is Map<*, *> -> HashMap<String, Any?>().apply {
            value.forEach { (k, v) -> put(k.toString(), toCiq(v)) }
        }
        is List<*> -> ArrayList<Any?>().apply { value.forEach { add(toCiq(it)) } }
        // Monkey C Number is 32-bit; keep small longs as Int so `instanceof Number` works.
        is Long -> if (value in Int.MIN_VALUE..Int.MAX_VALUE) value.toInt() else value
        is Double -> if (value == Math.floor(value) && value in -1e9..1e9) value.toInt() else value.toFloat()
        else -> value
    }

    fun JSONArray.objects(): List<JSONObject> =
        (0 until length()).mapNotNull { optJSONObject(it) }

    fun JSONObject.optNumber(key: String): Double? =
        if (has(key) && !isNull(key)) optDouble(key).takeIf { !it.isNaN() } else null
}
