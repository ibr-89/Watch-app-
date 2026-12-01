package com.venuplus.companion.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.venuplus.companion.GarminBridge
import com.venuplus.companion.Http
import com.venuplus.companion.Repository
import kotlinx.coroutines.launch
import org.json.JSONObject

@Composable
fun SettingsScreen(repo: Repository, bridge: GarminBridge, modifier: Modifier) {
    var url by remember { mutableStateOf(repo.webhookUrl) }
    var token by remember { mutableStateOf(repo.webhookToken) }
    var forward by remember { mutableStateOf(repo.autoForward) }
    var result by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    Column(
        modifier.fillMaxSize().padding(horizontal = 16.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Spacer(Modifier.padding(top = 8.dp))
        Text("Settings", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)

        Card(Modifier.fillMaxWidth()) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Forward to your server", fontWeight = FontWeight.SemiBold)
                Text(
                    "Every health payload received from the watch is POSTed as JSON (docs/PROTOCOL.md). " +
                        "Use this for your own database, Google Sheets (Apps Script), n8n, Home Assistant, InfluxDB...",
                    style = MaterialTheme.typography.bodySmall,
                )
                OutlinedTextField(url, { url = it; repo.webhookUrl = it }, Modifier.fillMaxWidth(),
                    label = { Text("Webhook URL") }, singleLine = true)
                OutlinedTextField(token, { token = it; repo.webhookToken = it }, Modifier.fillMaxWidth(),
                    label = { Text("Bearer token (optional)") }, singleLine = true,
                    visualTransformation = PasswordVisualTransformation())
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Auto-forward", Modifier.weight(1f))
                    Switch(forward, { forward = it; repo.autoForward = it })
                }
                OutlinedButton(onClick = {
                    result = "Sending test..."
                    scope.launch {
                        val r = Http.send(url, body = JSONObject().put("type", "test").put("now", repo.latest), token = token)
                        result = if (r.ok) "OK (HTTP ${r.code})" else "Failed: $r"
                    }
                }) { Text("Send test") }
                result?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
            }
        }

        Card(Modifier.fillMaxWidth()) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Watch", fontWeight = FontWeight.SemiBold)
                Text(
                    "Background export from the watch (works without this app open), HR alerts and up to 3 " +
                        "simple quick actions are configured in Garmin Connect → Devices → Venu 3 → " +
                        "Connect IQ apps → Venu Plus → Settings.",
                    style = MaterialTheme.typography.bodySmall,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = { bridge.refreshDevices() }) { Text("Reconnect") }
                    OutlinedButton(onClick = { bridge.ping() }) { Text("Ping watch") }
                }
            }
        }
        LogCard(bridge)
        Spacer(Modifier.padding(8.dp))
    }
}
