package com.venuplus.companion

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import com.venuplus.companion.Json.objects
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/** Writes health series + workout history to CSV and opens the share sheet. */
object CsvExport {

    private val iso = DateTimeFormatter.ISO_OFFSET_DATE_TIME.withZone(ZoneId.systemDefault())

    fun share(context: Context, repo: Repository) {
        val dir = File(context.cacheDir, "exports").apply { mkdirs() }

        val health = File(dir, "venu_health.csv")
        health.bufferedWriter().use { w ->
            w.write("epoch,local_time,metric,value\n")
            repo.allSeries().toSortedMap().forEach { (kind, map) ->
                map.forEach { (t, v) -> w.write("$t,${iso.format(Instant.ofEpochSecond(t))},$kind,$v\n") }
            }
        }

        val workouts = File(dir, "venu_workouts.csv")
        workouts.bufferedWriter().use { w ->
            w.write("start_epoch,local_time,name,duration_sec,phases_done,phases_total,avg_hr,max_hr,avg_rmssd_ms\n")
            repo.workoutHistory.objects().forEach { o ->
                val start = o.optLong("start")
                val name = o.optString("name").replace("\"", "'")
                w.write(
                    listOf(
                        start, iso.format(Instant.ofEpochSecond(start)), "\"$name\"",
                        o.opt("durationSec"), o.opt("phasesDone"), o.opt("phasesTotal"),
                        o.opt("avgHr"), o.opt("maxHr"), o.opt("avgRmssd")
                    ).joinToString(",") { it?.toString()?.takeIf { s -> s != "null" } ?: "" } + "\n"
                )
            }
        }

        val authority = "${context.packageName}.files"
        val uris = arrayListOf<Uri>(
            FileProvider.getUriForFile(context, authority, health),
            FileProvider.getUriForFile(context, authority, workouts),
        )
        val intent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "text/csv"
            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(intent, "Export Venu data").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
