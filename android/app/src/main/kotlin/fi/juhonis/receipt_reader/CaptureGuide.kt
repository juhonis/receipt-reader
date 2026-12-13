package fi.juhonis.receipt_reader

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.RectF
import android.view.View

internal class CaptureGuide(context: Context, private val pairing: Boolean) : View(context) {
    val frame = RectF()
    private val density = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 2 * density }
    private var target: PointF? = null
    private var color = Color.WHITE

    fun focus(point: PointF?, result: Boolean? = null) {
        target = point
        color = when (result) {
            true -> Color.rgb(80, 240, 160)
            false -> Color.rgb(255, 180, 60)
            null -> Color.WHITE
        }
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        if (frame.isEmpty) return
        val bounds = RectF(frame).apply {
            if (pairing) {
                val side = minOf(width(), height()) * .78f
                inset((width() - side) / 2, (height() - side) / 2)
            } else inset(width() * .12f, height() * .045f)
        }
        paint.style = Paint.Style.FILL
        paint.color = 0x55000000
        canvas.drawRect(frame.left, frame.top, frame.right, bounds.top, paint)
        canvas.drawRect(frame.left, bounds.bottom, frame.right, frame.bottom, paint)
        canvas.drawRect(frame.left, bounds.top, bounds.left, bounds.bottom, paint)
        canvas.drawRect(bounds.right, bounds.top, frame.right, bounds.bottom, paint)
        paint.style = Paint.Style.STROKE
        paint.color = Color.WHITE
        for (left in listOf(true, false)) for (top in listOf(true, false)) {
            val startX = if (left) bounds.left else bounds.right
            val startY = if (top) bounds.top else bounds.bottom
            canvas.drawLine(startX, startY, startX + density * (if (left) 22 else -22), startY, paint)
            canvas.drawLine(startX, startY, startX, startY + density * (if (top) 22 else -22), paint)
        }
        target?.let {
            paint.color = color
            canvas.drawCircle(it.x, it.y, 26 * density, paint)
        }
    }
}
