package com.venuplus.companion

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** Minimal HTTP helper (no extra dependency) for webhook forwarding and action tests. */
object Http {

    data class Result(val code: Int, val body: String, val error: String? = null) {
        val ok get() = code in 200..299
        override fun toString() = error ?: "HTTP $code ${body.take(120)}"
    }

    suspend fun send(
        url: String,
        method: String = "POST",
        body: JSONObject? = null,
        token: String? = null,
        headers: Map<String, String> = emptyMap(),
    ): Result = withContext(Dispatchers.IO) {
        try {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.requestMethod = method
            conn.connectTimeout = 15_000
            conn.readTimeout = 20_000
            if (!token.isNullOrBlank()) conn.setRequestProperty("Authorization", "Bearer $token")
            headers.forEach { (k, v) -> conn.setRequestProperty(k, v) }
            if (body != null && method != "GET") {
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/json")
                conn.outputStream.use { it.write(body.toString().toByteArray()) }
            }
            val code = conn.responseCode
            val text = (if (code < 400) conn.inputStream else conn.errorStream)
                ?.bufferedReader()?.use { it.readText() } ?: ""
            conn.disconnect()
            Result(code, text)
        } catch (e: Exception) {
            Result(-1, "", e.message ?: e.javaClass.simpleName)
        }
    }

    /** Same "$hr"-style template substitution the watch does (docs/PROTOCOL.md). */
    fun fillTemplate(body: JSONObject?, latest: JSONObject): JSONObject? {
        if (body == null) return null
        val out = JSONObject()
        for (k in body.keys()) {
            val v = body.get(k)
            out.put(k, when {
                v is JSONObject -> fillTemplate(v, latest)
                v is String && v.length > 1 && v.startsWith("$") -> {
                    val name = v.substring(1)
                    if (name == "ts") System.currentTimeMillis() / 1000 else latest.opt(name) ?: JSONObject.NULL
                }
                else -> v
            })
        }
        return out
    }
}
