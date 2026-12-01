package com.venuplus.companion.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.venuplus.companion.CsvExport
import com.venuplus.companion.GarminBridge
import com.venuplus.companion.Json.objects
import com.venuplus.companion.Repository
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun HealthScreen(repo: Repository, bridge: GarminBridge, modifier: Modifier) {
    val version by repo.version.collectAsState()
    val status by bridge.status.collectAsState()
    val deviceName by bridge.deviceName.collectAsState()
    val context = LocalContext.current
    var rangeDays by remember { mutableIntStateOf(1) }
    val now = System.currentTimeMillis() / 1000
    val latest = remember(version) { repo.latest }

    LazyColumn(
        modifier.fillMaxSize().padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item {
            Spacer(Modifier.padding(top = 8.dp))
            Text("Venu Plus", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            Text(
                (deviceName ?: "No watch") + " · " + status.label,
                color = if (status == GarminBridge.Status.READY) MaterialTheme.colorScheme.primary
                else MaterialTheme.colorScheme.error,
            )
        }
        item {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { bridge.requestSync(24) }) { Text("Sync from watch") }
                OutlinedButton(onClick = { CsvExport.share(context, repo) }) { Text("Export CSV") }
            }
        }

        // Latest values
        item {
            Card(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(16.dp)) {
                    val ts = latest.optLong("ts", 0)
                    Text(
                        if (ts > 0) "Latest · " + fmt(ts) else "No data yet. Open Venu Plus on the watch and tap Sync.",
                        style = MaterialTheme.typography.labelMedium,
                    )
                    Spacer(Modifier.padding(4.dp))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf(
                            "hr" to "Heart rate", "restHr" to "Resting HR", "bb" to "Body Battery",
                            "stress" to "Stress", "spo2" to "Pulse Ox", "resp" to "Respiration",
                            "steps" to "Steps", "floors" to "Floors", "activeMin" to "Active min",
                            "recoveryH" to "Recovery h",
                        ).forEach { (key, label) ->
                            if (latest.has(key)) Stat(label, latest.opt(key).toString())
                        }
                    }
                }
            }
        }

        // Range selector
        item {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(1 to "24 h", 7 to "7 days", 30 to "30 days").forEach { (d, label) ->
                    FilterChip(selected = rangeDays == d, onClick = { rangeDays = d }, label = { Text(label) })
                }
            }
        }

        // Charts
        items(Repository.KINDS) { kind ->
            val pts = remember(version, rangeDays, kind) { repo.series(kind, now - rangeDays * 86400L) }
            if (pts.isNotEmpty()) {
                Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(16.dp)) {
                        Row {
                            Text(Metric.title(kind), fontWeight = FontWeight.SemiBold, color = Metric.color(kind))
                            Spacer(Modifier.weight(1f))
                            val vals = pts.map { it.second }
                            Text(
                                "min ${vals.min().fmt1()} · avg ${vals.average().fmt1()} · max ${vals.max().fmt1()} ${Metric.unit(kind)}",
                                style = MaterialTheme.typography.labelSmall,
                            )
                        }
                        Spacer(Modifier.padding(4.dp))
                        LineChart(pts, Metric.color(kind), Metric.range(kind))
                    }
                }
            }
        }

        // Workout history
        item {
            val history = remember(version) { repo.workoutHistory.objects().reversed().take(20) }
            if (history.isNotEmpty()) {
                Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("Recent workouts", fontWeight = FontWeight.SemiBold)
                        history.forEach { w ->
                            val dur = w.optInt("durationSec")
                            Text(
                                "${fmt(w.optLong("start"))}  ${w.optString("name")}  " +
                                    "${dur / 60}:${"%02d".format(dur % 60)}  " +
                                    "HR ${w.opt("avgHr") ?: "-"}/${w.opt("maxHr") ?: "-"}  " +
                                    "HRV ${w.opt("avgRmssd") ?: "-"} ms",
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                    }
                }
            }
        }

        // Activity log
        item { LogCard(bridge) }
        item { Spacer(Modifier.padding(8.dp)) }
    }
}

@Composable
fun Stat(label: String, value: String) {
    Column(Modifier.width(96.dp)) {
        Text(value, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        Text(label, style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
fun LogCard(bridge: GarminBridge) {
    val log by bridge.log.collectAsState()
    if (log.isEmpty()) return
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp)) {
            Text("Connection log", fontWeight = FontWeight.SemiBold)
            log.take(8).forEach { Text(it, style = MaterialTheme.typography.bodySmall) }
        }
    }
}

private fun fmt(epoch: Long): String =
    SimpleDateFormat("EEE d MMM HH:mm", Locale.getDefault()).format(Date(epoch * 1000))

private fun Double.fmt1(): String =
    if (this == Math.floor(this) || this > 50) "%.0f".format(this) else "%.1f".format(this)
