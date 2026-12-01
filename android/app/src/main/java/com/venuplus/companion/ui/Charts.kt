package com.venuplus.companion.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp

object Metric {
    fun title(kind: String) = when (kind) {
        "hr" -> "Heart rate"; "stress" -> "Stress"; "bb" -> "Body Battery"
        "spo2" -> "Pulse Ox"; "temp" -> "Skin temperature"; else -> kind
    }

    fun unit(kind: String) = when (kind) {
        "hr" -> "bpm"; "spo2" -> "%"; "temp" -> "°C"; else -> ""
    }

    fun color(kind: String) = when (kind) {
        "hr" -> Color(0xFFFF4060); "stress" -> Color(0xFFFFA020); "bb" -> Color(0xFF30A0FF)
        "spo2" -> Color(0xFF40E0D0); "temp" -> Color(0xFFC080FF); else -> Color(0xFF50E070)
    }

    /** Fixed scales keep 0-100 metrics comparable day to day. */
    fun range(kind: String): ClosedFloatingPointRange<Double>? = when (kind) {
        "bb", "stress" -> 0.0..100.0
        else -> null
    }
}

/**
 * Line chart of (epochSec, value) points. Breaks the line on gaps larger than
 * `gapSec` (watch off the wrist, not synced).
 */
@Composable
fun LineChart(
    points: List<Pair<Long, Double>>,
    color: Color,
    fixed: ClosedFloatingPointRange<Double>?,
    modifier: Modifier = Modifier,
    gapSec: Long = 3 * 3600,
) {
    val grid = MaterialTheme.colorScheme.outlineVariant
    Canvas(modifier.fillMaxWidth().height(140.dp)) {
        repeat(5) { i ->
            val y = size.height * i / 4f
            drawLine(grid, Offset(0f, y), Offset(size.width, y), strokeWidth = 1f)
        }
        if (points.size < 2) return@Canvas
        val t0 = points.first().first.toDouble()
        val t1 = points.last().first.toDouble().coerceAtLeast(t0 + 1)
        var lo = fixed?.start ?: points.minOf { it.second }
        var hi = fixed?.endInclusive ?: points.maxOf { it.second }
        if (fixed == null) {
            val pad = (hi - lo) * 0.1 + 1
            lo -= pad; hi += pad
        }
        val path = Path()
        var prevT: Long? = null
        points.forEach { (t, v) ->
            val x = ((t - t0) / (t1 - t0) * size.width).toFloat()
            val y = (size.height - (v - lo) / (hi - lo) * size.height).toFloat()
            if (prevT == null || t - prevT!! > gapSec) path.moveTo(x, y) else path.lineTo(x, y)
            prevT = t
        }
        drawPath(path, color, style = Stroke(width = 3.dp.toPx()))
    }
}
