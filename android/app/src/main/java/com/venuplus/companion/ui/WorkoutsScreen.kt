package com.venuplus.companion.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.venuplus.companion.GarminBridge
import com.venuplus.companion.Json.objects
import com.venuplus.companion.Repository
import org.json.JSONArray
import org.json.JSONObject

private val SPORTS = listOf(
    Triple("Cardio", 10, 26),
    Triple("Strength", 10, 20),
    Triple("Run", 1, 0),
    Triple("Bike", 2, 0),
    Triple("Other", 0, 0),
)

@Composable
fun WorkoutsScreen(repo: Repository, bridge: GarminBridge, modifier: Modifier) {
    val version by repo.version.collectAsState()
    val list = remember(version) { repo.workouts.objects() }
    var editing by remember { mutableStateOf<Pair<Int, JSONObject>?>(null) }

    LazyColumn(
        modifier.fillMaxSize().padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item {
            Spacer(Modifier.padding(top = 8.dp))
            Text("Workouts", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            Text(
                "Build interval, strength and breathing workouts, then send them to the watch. " +
                    "Venu Plus must be open on the watch to receive them.",
                style = MaterialTheme.typography.bodySmall,
            )
            Spacer(Modifier.padding(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { bridge.pushWorkouts(repo.workouts) }) { Text("Send to watch") }
                OutlinedButton(onClick = { editing = -1 to JSONObject(NEW_WORKOUT) }) { Text("New") }
            }
        }
        itemsIndexed(list) { i, w ->
            Card(Modifier.fillMaxWidth().clickable { editing = i to JSONObject(w.toString()) }) {
                Column(Modifier.padding(16.dp)) {
                    Text(w.optString("name"), fontWeight = FontWeight.SemiBold)
                    Text(describe(w), style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        item { Spacer(Modifier.padding(8.dp)) }
    }

    editing?.let { (index, w) ->
        WorkoutEditor(
            initial = w,
            onDismiss = { editing = null },
            onDelete = if (index >= 0) ({
                val arr = JSONArray(); list.forEachIndexed { j, o -> if (j != index) arr.put(o) }
                repo.setWorkouts(arr); editing = null
            }) else null,
            onSave = { updated ->
                val arr = JSONArray()
                list.forEachIndexed { j, o -> arr.put(if (j == index) updated else o) }
                if (index < 0) arr.put(updated)
                repo.setWorkouts(arr); editing = null
            },
        )
    }
}

private const val NEW_WORKOUT =
    """{"name":"My workout","sport":10,"subSport":26,"warmup":300,"cooldown":180,"rounds":6,
        "steps":[{"name":"Work","sec":45,"kind":"work"},{"name":"Rest","sec":15,"kind":"rest"}]}"""

private fun describe(w: JSONObject): String {
    val steps = w.optJSONArray("steps")?.objects() ?: emptyList()
    val stepTxt = steps.joinToString(" / ") { s ->
        val sec = s.optInt("sec")
        s.optString("name") + " " + (if (sec == 0) "open" else "${sec}s")
    }
    val rounds = w.optInt("rounds", 1)
    var total = w.optInt("warmup") + w.optInt("cooldown") + rounds * steps.sumOf { it.optInt("sec") }
    if (steps.size > 1 && steps.last().optString("kind") == "rest") total -= steps.last().optInt("sec")
    return "${rounds}× [$stepTxt]" + (if (total > 0) " · ~${(total + 59) / 60} min" else "")
}

/** Steps are edited as text lines: "Name, seconds, kind" (seconds 0 = until tap). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WorkoutEditor(
    initial: JSONObject,
    onDismiss: () -> Unit,
    onDelete: (() -> Unit)?,
    onSave: (JSONObject) -> Unit,
) {
    var name by remember { mutableStateOf(initial.optString("name")) }
    var rounds by remember { mutableStateOf(initial.optInt("rounds", 1).toString()) }
    var warmup by remember { mutableStateOf(initial.optInt("warmup").toString()) }
    var cooldown by remember { mutableStateOf(initial.optInt("cooldown").toString()) }
    var hrHigh by remember { mutableStateOf(initial.optInt("hrHigh").toString()) }
    var hrLow by remember { mutableStateOf(initial.optInt("hrLow").toString()) }
    var gps by remember { mutableStateOf(initial.optBoolean("gps")) }
    var sport by remember {
        mutableStateOf(
            SPORTS.indexOfFirst { it.second == initial.optInt("sport") && it.third == initial.optInt("subSport") }
                .let { if (it < 0) 0 else it }
        )
    }
    var steps by remember {
        mutableStateOf(
            (initial.optJSONArray("steps")?.objects() ?: emptyList()).joinToString("\n") {
                "${it.optString("name")}, ${it.optInt("sec")}, ${it.optString("kind", "work")}"
            }
        )
    }
    var error by remember { mutableStateOf<String?>(null) }
    val num = KeyboardOptions(keyboardType = KeyboardType.Number)

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Edit workout") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text("Name") }, singleLine = true)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    SPORTS.forEachIndexed { i, s ->
                        FilterChip(selected = sport == i, onClick = { sport = i }, label = { Text(s.first) })
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(warmup, { warmup = it }, Modifier.weight(1f), label = { Text("Warm-up s") }, keyboardOptions = num, singleLine = true)
                    OutlinedTextField(rounds, { rounds = it }, Modifier.weight(1f), label = { Text("Rounds") }, keyboardOptions = num, singleLine = true)
                    OutlinedTextField(cooldown, { cooldown = it }, Modifier.weight(1f), label = { Text("Cool-down s") }, keyboardOptions = num, singleLine = true)
                }
                OutlinedTextField(
                    steps, { steps = it },
                    label = { Text("Steps: name, seconds, kind") },
                    supportingText = { Text("kind = work | rest | breathe. Seconds 0 = until you tap.") },
                    minLines = 3,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(hrHigh, { hrHigh = it }, Modifier.weight(1f), label = { Text("HR high alert") }, keyboardOptions = num, singleLine = true)
                    OutlinedTextField(hrLow, { hrLow = it }, Modifier.weight(1f), label = { Text("HR low alert") }, keyboardOptions = num, singleLine = true)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Record GPS", Modifier.weight(1f))
                    Switch(gps, { gps = it })
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val parsed = JSONArray()
                for (line in steps.lines().map { it.trim() }.filter { it.isNotEmpty() }) {
                    val parts = line.split(",").map { it.trim() }
                    val sec = parts.getOrNull(1)?.toIntOrNull()
                    if (parts[0].isEmpty() || sec == null || sec < 0) {
                        error = "Can't read step \"$line\""; return@TextButton
                    }
                    val kind = parts.getOrNull(2)?.lowercase()?.takeIf { it in listOf("work", "rest", "breathe", "warmup", "cooldown") } ?: "work"
                    parsed.put(JSONObject().put("name", parts[0]).put("sec", sec).put("kind", kind))
                }
                if (parsed.length() == 0) { error = "Add at least one step"; return@TextButton }
                val s = SPORTS[sport]
                onSave(
                    JSONObject()
                        .put("name", name.ifBlank { "Workout" })
                        .put("sport", s.second).put("subSport", s.third)
                        .put("warmup", warmup.toIntOrNull() ?: 0)
                        .put("cooldown", cooldown.toIntOrNull() ?: 0)
                        .put("rounds", (rounds.toIntOrNull() ?: 1).coerceIn(1, 99))
                        .put("hrHigh", hrHigh.toIntOrNull() ?: 0)
                        .put("hrLow", hrLow.toIntOrNull() ?: 0)
                        .put("gps", gps)
                        .put("steps", parsed)
                )
            }) { Text("Save") }
        },
        dismissButton = {
            Row {
                onDelete?.let { TextButton(onClick = it) { Text("Delete", color = MaterialTheme.colorScheme.error) } }
                TextButton(onClick = onDismiss) { Text("Cancel") }
            }
        },
    )
}
