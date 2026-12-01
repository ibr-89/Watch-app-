package com.venuplus.companion

import android.content.Context
import android.util.Log
import com.garmin.android.connectiq.ConnectIQ
import com.garmin.android.connectiq.IQApp
import com.garmin.android.connectiq.IQDevice
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Wraps the Connect IQ companion SDK: finds the Venu 3, listens for messages
 * from the Venu Plus watch app and sends commands to it.
 */
class GarminBridge(private val context: Context, private val repo: Repository) {

    companion object {
        /** Must match the id in watch/manifest.xml. */
        const val APP_ID = "1cf5c75bb48e4a989021438e113d44ac"
        private const val TAG = "GarminBridge"
    }

    enum class Status(val label: String) {
        STARTING("Connecting to Garmin Connect..."),
        SDK_ERROR("Garmin Connect app missing or outdated"),
        NO_DEVICE("No paired Garmin watch found"),
        DISCONNECTED("Watch not connected"),
        APP_MISSING("Install Venu Plus on the watch"),
        READY("Connected"),
    }

    private val ciq: ConnectIQ = ConnectIQ.getInstance(context, ConnectIQ.IQConnectType.WIRELESS)
    private val app = IQApp(APP_ID)
    private var device: IQDevice? = null
    private var sdkReady = false
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    private val _status = MutableStateFlow(Status.STARTING)
    val status: StateFlow<Status> = _status
    private val _deviceName = MutableStateFlow<String?>(null)
    val deviceName: StateFlow<String?> = _deviceName
    private val _log = MutableStateFlow<List<String>>(emptyList())
    val log: StateFlow<List<String>> = _log

    private var started = false

    fun start() {
        if (started) return // Activity recreation (rotation) must not re-initialize the SDK
        started = true
        ciq.initialize(context, true, object : ConnectIQ.ConnectIQListener {
            override fun onSdkReady() {
                sdkReady = true
                log("Connect IQ SDK ready")
                refreshDevices()
            }

            override fun onInitializeError(status: ConnectIQ.IQSdkErrorStatus?) {
                log("SDK init error: $status")
                _status.value = Status.SDK_ERROR
            }

            override fun onSdkShutDown() {
                sdkReady = false
            }
        })
    }

    fun shutdown() {
        try {
            ciq.unregisterAllForEvents()
            ciq.shutdown(context)
        } catch (e: Exception) {
            Log.w(TAG, "shutdown", e)
        }
    }

    /** Pick a connected watch (preferring a Venu) and subscribe to its events. */
    fun refreshDevices() {
        if (!sdkReady) return
        try {
            val devices = ciq.knownDevices ?: emptyList()
            if (devices.isEmpty()) {
                _status.value = Status.NO_DEVICE
                return
            }
            devices.forEach { d -> d.status = ciq.getDeviceStatus(d) }
            val chosen = devices.sortedWith(
                compareByDescending<IQDevice> { it.status == IQDevice.IQDeviceStatus.CONNECTED }
                    .thenByDescending { it.friendlyName?.contains("venu", ignoreCase = true) == true }
            ).first()
            device?.let { ciq.unregisterForEvents(it) }
            device = chosen
            _deviceName.value = chosen.friendlyName
            ciq.registerForDeviceEvents(chosen) { d, st ->
                log("${d.friendlyName}: $st")
                if (st == IQDevice.IQDeviceStatus.CONNECTED) checkApp(d) else _status.value = Status.DISCONNECTED
            }
            ciq.registerForAppEvents(chosen, app) { _, _, messages, st ->
                if (st == ConnectIQ.IQMessageStatus.SUCCESS) {
                    messages.forEach { onMessage(it) }
                } else {
                    log("Receive failed: $st")
                }
            }
            if (chosen.status == IQDevice.IQDeviceStatus.CONNECTED) checkApp(chosen)
            else _status.value = Status.DISCONNECTED
        } catch (e: Exception) {
            log("Device error: ${e.message}")
            _status.value = Status.SDK_ERROR
        }
    }

    private fun checkApp(d: IQDevice) {
        ciq.getApplicationInfo(APP_ID, d, object : ConnectIQ.IQApplicationInfoListener {
            override fun onApplicationInfoReceived(info: IQApp) {
                _status.value = Status.READY
            }

            override fun onApplicationNotInstalled(applicationId: String) {
                _status.value = Status.APP_MISSING
            }
        })
    }

    private fun onMessage(raw: Any?) {
        val json = Json.fromCiq(raw) as? JSONObject ?: return
        val type = repo.ingest(json)
        when (type) {
            "health" -> {
                log("Health data received (${json.optJSONObject("series")?.length() ?: 0} series)")
                if (repo.autoForward && repo.webhookUrl.isNotBlank()) forward(json)
            }
            "workout" -> log("Workout saved: ${json.optString("name")}")
            "ack" -> log("Watch stored ${json.optInt("count")} items (${json.optString("cmd")})")
            "pong" -> log("Watch replied to ping")
            else -> log("Unknown message: $type")
        }
    }

    private fun forward(json: JSONObject) {
        scope.launch {
            val r = Http.send(repo.webhookUrl, body = json, token = repo.webhookToken)
            log(if (r.ok) "Forwarded to webhook (HTTP ${r.code})" else "Webhook failed: $r")
        }
    }

    // ------------------------------------------------------------ commands

    fun requestSync(hours: Int = 24) = send(JSONObject().put("cmd", "requestSync").put("hours", hours))
    fun ping() = send(JSONObject().put("cmd", "ping"))
    fun pushWorkouts(list: JSONArray) = send(JSONObject().put("cmd", "setWorkouts").put("workouts", list))
    fun pushActions(list: JSONArray) = send(JSONObject().put("cmd", "setActions").put("actions", list))

    private fun send(msg: JSONObject) {
        val d = device
        if (d == null || !sdkReady) {
            log("No watch connected")
            return
        }
        try {
            ciq.sendMessage(d, app, Json.toCiq(msg)) { _, _, st ->
                log(
                    if (st == ConnectIQ.IQMessageStatus.SUCCESS) "Sent ${msg.optString("cmd")}"
                    else "Send failed: $st (open Venu Plus on the watch)"
                )
            }
        } catch (e: Exception) {
            log("Send error: ${e.message}")
        }
    }

    private fun log(line: String) {
        Log.i(TAG, line)
        val ts = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
        _log.value = (listOf("$ts  $line") + _log.value).take(50)
    }
}
