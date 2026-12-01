package com.venuplus.companion.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.venuplus.companion.GarminBridge
import com.venuplus.companion.Http
import com.venuplus.companion.Json.objects
import com.venuplus.companion.Repository
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

private val TEMPLATES = listOf(
    "Home Assistant script" to """{"name":"Good night","url":"https://YOUR-HA/api/services/script/turn_on","method":"POST","token":"","body":{"entity_id":"script.good_night"}}""",
    "Webhook + health" to """{"name":"Log my HR","url":"https://example.com/hook","method":"POST","token":"","body":{"hr":"${'$'}hr","stress":"${'$'}stress","bb":"${'$'}bb","ts":"${'$'}ts"}}""",
    "Blank" to """{"name":"New action","url":"https://","method":"POST","token":"","body":{}}""",
)

@Composable
fun ActionsScreen(repo: Repository, bridge: GarminBridge, modifier: Modifier) {
    val version by repo.version.collectAsState()
    val list = remember(version) { repo.actions.objects() }
    var editing by remember { mutableStateOf<Pair<Int, JSONObject>?>(null) }
    var pickTemplate by remember { mutableStateOf(false) }

    LazyColumn(
        modifier.fillMaxSize().padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item {
            Spacer(Modifier.padding(top = 8.dp))
            Text("Quick actions", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            Text(
                "One-tap web requests from the watch: smart home, logging, automations. " +
                    "Body values like \"\$hr\", \"\$stress\", \"\$bb\", \"\$spo2\", \"\$steps\", \"\$rmssd\", \"\$ts\" " +
                    "are filled in on the watch. URLs must be https.",
                style = MaterialTheme.typography.bodySmall,
            )
            Spacer(Modifier.padding(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { bridge.pushActions(repo.actions) }) { Text("Send to watch") }
                OutlinedButton(onClick = { pickTemplate = true }) { Text("New") }
            }
        }
        itemsIndexed(list) { i, a ->
            Card(Modifier.fillMaxWidth().clickable { editing = i to JSONObject(a.toString()) }) {
                Column(Modifier.padding(16.dp)) {
                    Text(a.optString("name"), fontWeight = FontWeight.SemiBold)
                    Text("${a.optString("method", "POST")} ${a.optString("url")}", style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        item { Spacer(Modifier.padding(8.dp)) }
    }

    if (pickTemplate) {
        AlertDialog(
            onDismissRequest = { pickTemplate = false },
            title = { Text("Start from") },
            text = {
                Column {
                    TEMPLATES.forEach { (label, json) ->
                        TextButton(onClick = { pickTemplate = false; editing = -1 to JSONObject(json) }) { Text(label) }
                    }
                }
            },
            confirmButton = {},
        )
    }

    editing?.let { (index, a) ->
        ActionEditor(
            repo = repo,
            initial = a,
            onDismiss = { editing = null },
            onDelete = if (index >= 0) ({
                val arr = JSONArray(); list.forEachIndexed { j, o -> if (j != index) arr.put(o) }
                repo.setActions(arr); editing = null
            }) else null,
            onSave = { updated ->
                val arr = JSONArray()
                list.forEachIndexed { j, o -> arr.put(if (j == index) updated else o) }
                if (index < 0) arr.put(updated)
                repo.setActions(arr); editing = null
            },
        )
    }
}

@Composable
private fun ActionEditor(
    repo: Repository,
    initial: JSONObject,
    onDismiss: () -> Unit,
    onDelete: (() -> Unit)?,
    onSave: (JSONObject) -> Unit,
) {
    var name by remember { mutableStateOf(initial.optString("name")) }
    var url by remember { mutableStateOf(initial.optString("url")) }
    var method by remember { mutableStateOf(initial.optString("method", "POST")) }
    var token by remember { mutableStateOf(initial.optString("token")) }
    var body by remember { mutableStateOf(initial.optJSONObject("body")?.toString(2) ?: "{}") }
    var message by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    fun build(): JSONObject? {
        val parsed = try { JSONObject(body.ifBlank { "{}" }) } catch (e: Exception) {
            message = "Body must be a JSON object"; return null
        }
        if (!url.startsWith("https://")) { message = "URL must start with https://"; return null }
        return JSONObject().put("name", name.ifBlank { "Action" }).put("url", url.trim())
            .put("method", method).put("token", token.trim()).put("body", parsed)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Edit action") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text("Name on watch") }, singleLine = true)
                OutlinedTextField(url, { url = it }, label = { Text("URL (https)") }, singleLine = true)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("POST", "GET", "PUT").forEach { m ->
                        FilterChip(selected = method == m, onClick = { method = m }, label = { Text(m) })
                    }
                }
                OutlinedTextField(token, { token = it }, label = { Text("Bearer token (optional)") }, singleLine = true)
                OutlinedTextField(body, { body = it }, label = { Text("JSON body") }, minLines = 4)
                message?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                TextButton(onClick = {
                    val a = build() ?: return@TextButton
                    message = "Testing from phone..."
                    scope.launch {
                        val r = Http.send(
                            a.getString("url"), a.getString("method"),
                            Http.fillTemplate(a.optJSONObject("body"), repo.latest), a.optString("token"),
                        )
                        message = if (r.ok) "Works: HTTP ${r.code}" else "Failed: $r"
                    }
                }) { Text("Test from phone") }
            }
        },
        confirmButton = { TextButton(onClick = { build()?.let(onSave) }) { Text("Save") } },
        dismissButton = {
            Row {
                onDelete?.let { TextButton(onClick = it) { Text("Delete", color = MaterialTheme.colorScheme.error) } }
                TextButton(onClick = onDismiss) { Text("Cancel") }
            }
        },
    )
}
