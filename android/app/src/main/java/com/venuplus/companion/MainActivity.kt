package com.venuplus.companion

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.venuplus.companion.ui.ActionsScreen
import com.venuplus.companion.ui.HealthScreen
import com.venuplus.companion.ui.SettingsScreen
import com.venuplus.companion.ui.WorkoutsScreen

class MainActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as VenuPlusApplication
        app.bridge.start()

        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                var tab by rememberSaveable { mutableIntStateOf(0) }
                val tabs = listOf(
                    "Health" to Icons.Filled.FavoriteBorder,
                    "Workouts" to Icons.Filled.FitnessCenter,
                    "Actions" to Icons.Filled.Bolt,
                    "Settings" to Icons.Filled.Settings,
                )
                Scaffold(
                    bottomBar = {
                        NavigationBar {
                            tabs.forEachIndexed { i, (label, icon) ->
                                NavigationBarItem(
                                    selected = tab == i,
                                    onClick = { tab = i },
                                    icon = { Icon(icon, contentDescription = label) },
                                    label = { Text(label) },
                                )
                            }
                        }
                    }
                ) { padding ->
                    val m = Modifier.padding(padding)
                    when (tab) {
                        0 -> HealthScreen(app.repo, app.bridge, m)
                        1 -> WorkoutsScreen(app.repo, app.bridge, m)
                        2 -> ActionsScreen(app.repo, app.bridge, m)
                        else -> SettingsScreen(app.repo, app.bridge, m)
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        (application as VenuPlusApplication).bridge.refreshDevices()
    }

    override fun onDestroy() {
        if (isFinishing) (application as VenuPlusApplication).bridge.shutdown()
        super.onDestroy()
    }
}
