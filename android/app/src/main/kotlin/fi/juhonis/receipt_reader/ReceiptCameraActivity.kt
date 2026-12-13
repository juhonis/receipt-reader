package fi.juhonis.receipt_reader

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.PointF
import android.graphics.drawable.GradientDrawable
import android.hardware.camera2.params.MeteringRectangle
import android.graphics.SurfaceTexture
import android.hardware.camera2.*
import android.media.ImageReader
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Size
import android.view.*
import android.widget.*
import kotlin.math.abs
import kotlin.math.min

/** App-owned camera preview and bounded, in-memory JPEG capture. No storage APIs. */
class ReceiptCameraActivity : Activity(), TextureView.SurfaceTextureListener {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var token: String
    private lateinit var preview: TextureView
    private lateinit var shutter: Button
    private lateinit var light: Button
    private lateinit var status: TextView
    private var camera: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var images: ImageReader? = null
    private var previewSurface: Surface? = null
    private var previewSize = Size(640, 480)
    private var characteristics: CameraCharacteristics? = null
    private var opening = false
    private var capturing = false
    private var torch = false
    private var resumed = false
    private var generation = 0
    private var captureTimeout: Runnable? = null
    private lateinit var guide: CaptureGuide
    private lateinit var hint: TextView
    private var focusPoint: PointF? = null
    private var focusing = false
    private var focusSequence = 0
    private var autoFocus = false
    private var continuous = false
    private val focusTimeout = Runnable { finishFocus(false) }
    private val resetFocus = Runnable {
        if (!capturing && resumed && session != null) {
            cancelFocus()
            repeatPreview()
        }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        token = intent.getStringExtra("captureToken") ?: ""
        if (!CameraMemory.active(token)) { finish(); return }
        // Do not let Android retain camera preview pixels in the recents thumbnail.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val root = LinearLayout(this).apply {
            this.orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.BLACK)
            setOnApplyWindowInsetsListener { view, insets ->
                if (android.os.Build.VERSION.SDK_INT >= 30) {
                    val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                    view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
                } else {
                    @Suppress("DEPRECATION")
                    view.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop,
                        insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
                }
                insets
            }
        }
        val pairing = intent.getBooleanExtra("pairing", false)
        status = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 16f
            gravity = Gravity.CENTER
            setPadding(20, 16, 20, 16)
            text = getString(if (pairing) R.string.camera_pairing_hint else R.string.camera_hint)
        }
        preview = TextureView(this).apply { surfaceTextureListener = this@ReceiptCameraActivity }
        guide = CaptureGuide(this, pairing)
        val taps = GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(event: MotionEvent) = true
            override fun onSingleTapUp(event: MotionEvent): Boolean {
                if (!capturing && guide.frame.contains(event.x, event.y)) focus(PointF(event.x, event.y))
                return true
            }
        })
        guide.setOnTouchListener { _, event -> taps.onTouchEvent(event) }
        val controls = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            setPadding(12, 12, 12, 12)
        }
        controls.addView(Button(this).apply {
            text = getString(R.string.camera_cancel)
            setOnClickListener { finish() }
        })
        controls.addView(status, LinearLayout.LayoutParams(0, -2, 1f))
        shutter = Button(this).apply {
            contentDescription = getString(R.string.camera_capture)
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
                setStroke((4 * resources.displayMetrics.density).toInt(), Color.LTGRAY)
            }
            isEnabled = false
            setOnClickListener { capture() }
        }
        light = Button(this).apply {
            text = getString(R.string.camera_light_off)
            isEnabled = false
            setOnClickListener {
                torch = !torch
                text = getString(if (torch) R.string.camera_light_on else R.string.camera_light_off)
                repeatPreview()
            }
        }
        controls.addView(light)
        root.addView(controls)
        root.addView(FrameLayout(this).apply {
            addView(preview)
            addView(guide)
        }, LinearLayout.LayoutParams(-1, 0, 1f))
        hint = TextView(this).apply {
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setPadding(12, 12, 12, 12)
        }
        root.addView(hint)
        val diameter = (72 * resources.displayMetrics.density).toInt()
        root.addView(shutter, LinearLayout.LayoutParams(diameter, diameter).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            bottomMargin = diameter / 6
        })
        setContentView(root)
    }

    override fun onResume() {
        super.onResume()
        if (!::preview.isInitialized) return
        resumed = true
        if (preview.isAvailable) openCamera()
    }

    override fun onPause() {
        resumed = false
        closeCamera()
        // Leaving capture cancels it rather than keeping a background camera/photo.
        if (!isFinishing) finish()
        super.onPause()
    }

    override fun onDestroy() {
        closeCamera()
        super.onDestroy()
    }

    override fun finish() {
        if (::token.isInitialized) CameraMemory.complete(token, CameraMemory.Outcome())
        super.finish()
    }

    override fun onConfigurationChanged(config: Configuration) {
        super.onConfigurationChanged(config)
        preview.post { transform() }
    }

    private fun complete(value: CameraMemory.Outcome) {
        if (!CameraMemory.complete(token, value)) value.bytes?.fill(0)
        finish()
    }

    private fun openCamera() {
        if (!resumed || opening || camera != null || isFinishing) return
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            complete(CameraMemory.Outcome(error = "camera_denied")); return
        }
        opening = true
        val attempt = ++generation
        try {
            val manager = getSystemService(CAMERA_SERVICE) as CameraManager
            val id = manager.cameraIdList.firstOrNull {
                manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
            } ?: throw IllegalStateException()
            val info = manager.getCameraCharacteristics(id)
            characteristics = info
            val modes = info.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: intArrayOf()
            autoFocus = CaptureRequest.CONTROL_AF_MODE_AUTO in modes
            continuous = CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE in modes
            hint.text = if (autoFocus || continuous) getString(R.string.camera_tap) else ""
            val map = info.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: throw IllegalStateException()
            val jpeg = map.getOutputSizes(ImageFormat.JPEG).filter {
                it.width.toLong() * it.height <= 12_000_000 && it.width <= 12000 && it.height <= 12000
            }.maxByOrNull { it.width.toLong() * it.height } ?: throw IllegalStateException()
            val ratio = jpeg.width.toDouble() / jpeg.height
            previewSize = map.getOutputSizes(SurfaceTexture::class.java).filter {
                it.width <= 1920 && it.height <= 1440
            }.minByOrNull {
                abs(it.width.toDouble() / it.height - ratio) * 10000 + abs(it.width - 1280)
            } ?: throw IllegalStateException()
            images = ImageReader.newInstance(jpeg.width, jpeg.height, ImageFormat.JPEG, 1).apply {
                setOnImageAvailableListener({ reader ->
                    try {
                        val bytes = reader.acquireNextImage()?.use { image ->
                            val buffer = image.planes[0].buffer
                            if (buffer.remaining() > 20 * 1024 * 1024) throw IllegalArgumentException()
                            ByteArray(buffer.remaining()).also { buffer.get(it) }
                        } ?: return@setOnImageAvailableListener
                        if (resumed && capturing && !isFinishing) complete(CameraMemory.Outcome(bytes))
                        else bytes.fill(0)
                    } catch (_: Exception) {
                        if (resumed && !isFinishing) complete(CameraMemory.Outcome(error = "capture_failed"))
                    }
                }, main)
            }
            manager.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(device: CameraDevice) {
                    if (!resumed || isFinishing || generation != attempt || !preview.isAvailable) {
                        device.close(); return
                    }
                    opening = false
                    camera = device
                    try { startPreview() } catch (_: Exception) { unavailable() }
                }
                override fun onDisconnected(device: CameraDevice) {
                    device.close(); if (generation == attempt) unavailable()
                }
                override fun onError(device: CameraDevice, error: Int) {
                    device.close(); if (generation == attempt) unavailable()
                }
            }, main)
        } catch (_: Exception) { unavailable() }
    }

    @Suppress("DEPRECATION")
    private fun startPreview() {
        val device = camera ?: return
        val texture = preview.surfaceTexture ?: throw IllegalStateException()
        texture.setDefaultBufferSize(previewSize.width, previewSize.height)
        val surface = Surface(texture)
        previewSurface = surface
        transform()
        device.createCaptureSession(listOf(surface, images!!.surface), object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(value: CameraCaptureSession) {
                if (!resumed || isFinishing || camera !== device || previewSurface !== surface) {
                    value.close(); return
                }
                session = value
                repeatPreview()
            }
            override fun onConfigureFailed(value: CameraCaptureSession) { value.close(); unavailable() }
        }, main)
    }

    private fun settings(request: CaptureRequest.Builder) {
        request.set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO)
        if (autoFocus && (focusPoint != null || !continuous)) {
            request.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_AUTO)
        } else if (continuous) {
            request.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
        }
        focusPoint?.let { meter(request, it) }
        request.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
        request.set(CaptureRequest.FLASH_MODE, if (torch) CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF)
    }

    private fun meter(request: CaptureRequest.Builder, point: PointF) {
        val info = characteristics ?: return
        val sensor = info.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE) ?: return
        val frame = guide.frame
        if (frame.isEmpty) return
        val normalized = floatArrayOf((point.x - frame.centerX()) / frame.width(),
            (point.y - frame.centerY()) / frame.height())
        Matrix().apply { setRotate(-jpegRotation().toFloat()) }.mapPoints(normalized)
        val scale = min(sensor.width().toFloat() / previewSize.width, sensor.height().toFloat() / previewSize.height)
        val size = (min(sensor.width(), sensor.height()) / 8).coerceAtLeast(1)
        val left = (sensor.centerX() + normalized[0] * previewSize.width * scale).toInt() - size / 2
        val top = (sensor.centerY() + normalized[1] * previewSize.height * scale).toInt() - size / 2
        val region = arrayOf(MeteringRectangle(left.coerceIn(sensor.left, sensor.right - size),
            top.coerceIn(sensor.top, sensor.bottom - size), size, size, MeteringRectangle.METERING_WEIGHT_MAX))
        if ((info.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0) > 0)
            request.set(CaptureRequest.CONTROL_AF_REGIONS, region)
        if ((info.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0) > 0)
            request.set(CaptureRequest.CONTROL_AE_REGIONS, region)
    }

    private fun trigger(value: Int) {
        val request = camera?.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW) ?: return
        request.addTarget(previewSurface ?: return)
        settings(request)
        request.set(CaptureRequest.CONTROL_AF_TRIGGER, value)
        session?.capture(request.build(), null, main)
    }

    private fun cancelFocus() {
        main.removeCallbacks(resetFocus)
        main.removeCallbacks(focusTimeout)
        if (focusPoint != null) {
            try { trigger(CaptureRequest.CONTROL_AF_TRIGGER_CANCEL) } catch (_: Exception) { }
        }
        focusSequence++
        focusPoint = null
        focusing = false
        guide.focus(null)
        hint.setText(R.string.camera_tap)
    }

    private fun focus(point: PointF) {
        if (!(autoFocus || continuous) || session == null || !resumed || isFinishing) return
        cancelFocus()
        focusPoint = point
        focusing = true
        hint.setText(R.string.camera_focusing)
        guide.focus(point)
        main.postDelayed(focusTimeout, 1000)
        try {
            trigger(CaptureRequest.CONTROL_AF_TRIGGER_START)
            repeatPreview()
        } catch (_: Exception) {
            cancelFocus()
            if (capturing) takePhoto() else repeatPreview()
        }
    }

    private fun finishFocus(success: Boolean) {
        if (!focusing || !resumed || isFinishing) return
        focusing = false
        main.removeCallbacks(focusTimeout)
        guide.focus(focusPoint, success)
        hint.setText(if (success) R.string.camera_focused else R.string.camera_retry)
        if (capturing) takePhoto() else main.postDelayed(resetFocus, 2400)
    }

    private fun repeatPreview() {
        try {
            val request = camera?.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW) ?: return
            request.addTarget(previewSurface ?: return)
            settings(request)
            val sequence = focusSequence
            session?.setRepeatingRequest(request.build(), object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(value: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult) {
                    if (value !== session || sequence != focusSequence) return
                    if (focusing) when (result.get(CaptureResult.CONTROL_AF_STATE)) {
                        CaptureResult.CONTROL_AF_STATE_FOCUSED_LOCKED -> finishFocus(true)
                        CaptureResult.CONTROL_AF_STATE_NOT_FOCUSED_LOCKED -> finishFocus(false)
                    }
                    if (!capturing && resumed && !isFinishing) {
                        shutter.isEnabled = true
                        light.isEnabled = characteristics?.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                    }
                }
            }, main)
        } catch (_: Exception) { unavailable() }
    }

    private fun capture() {
        if (capturing || camera == null || session == null) return
        capturing = true
        shutter.isEnabled = false
        light.isEnabled = false
        if (focusing) return
        if (focusPoint == null && (autoFocus || continuous)) {
            focus(PointF(guide.frame.centerX(), guide.frame.centerY()))
        } else takePhoto()
    }

    private fun takePhoto() {
        status.text = getString(R.string.camera_capturing)
        try {
            val request = camera!!.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
            request.addTarget(images!!.surface)
            settings(request)
            request.set(CaptureRequest.JPEG_ORIENTATION, jpegRotation())
            request.set(CaptureRequest.JPEG_QUALITY, 95.toByte())
            session!!.capture(request.build(), object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureFailed(value: CameraCaptureSession, request: CaptureRequest, failure: CaptureFailure) {
                    if (resumed && !isFinishing) complete(CameraMemory.Outcome(error = "capture_failed"))
                }
            }, main)
            captureTimeout = Runnable {
                if (capturing && resumed && !isFinishing) complete(CameraMemory.Outcome(error = "capture_failed"))
            }.also { main.postDelayed(it, 15000) }
        } catch (_: Exception) { complete(CameraMemory.Outcome(error = "capture_failed")) }
    }

    @Suppress("DEPRECATION")
    private fun displayDegrees() = when (windowManager.defaultDisplay.rotation) {
        Surface.ROTATION_90 -> 90
        Surface.ROTATION_180 -> 180
        Surface.ROTATION_270 -> 270
        else -> 0
    }
    private fun jpegRotation() = ((characteristics?.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90) + 360 - displayDegrees()) % 360

    private fun transform() {
        if (preview.width == 0 || preview.height == 0) return
        val degrees = displayDegrees()
        // Camera2's SurfaceTexture producer already applies sensor orientation.
        // Undo the TextureView stretch in those upright coordinates, then account
        // only for display rotation. Applying sensor rotation here rotates twice.
        val sensor = characteristics?.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        val naturalWidth = if (sensor % 180 != 0) previewSize.height else previewSize.width
        val naturalHeight = if (sensor % 180 != 0) previewSize.width else previewSize.height
        val rotation = (360 - degrees) % 360
        val swapped = rotation % 180 != 0
        val width = if (swapped) naturalHeight else naturalWidth
        val height = if (swapped) naturalWidth else naturalHeight
        val scale = min(preview.width.toFloat() / width, preview.height.toFloat() / height)
        guide.frame.set(0f, 0f, width * scale, height * scale)
        guide.frame.offset((preview.width - width * scale) / 2, (preview.height - height * scale) / 2)
        guide.invalidate()
        preview.setTransform(Matrix().apply {
            setScale(naturalWidth.toFloat() / preview.width, naturalHeight.toFloat() / preview.height)
            postTranslate(-naturalWidth / 2f, -naturalHeight / 2f)
            postRotate(rotation.toFloat())
            postScale(scale, scale)
            postTranslate(preview.width / 2f, preview.height / 2f)
        })
    }

    private fun unavailable() {
        opening = false
        if (resumed && !isFinishing) complete(CameraMemory.Outcome(error = "camera_unavailable"))
    }

    private fun closeCamera() {
        generation++
        main.removeCallbacks(resetFocus)
        main.removeCallbacks(focusTimeout)
        focusing = false
        focusPoint = null
        captureTimeout?.let { main.removeCallbacks(it) }
        captureTimeout = null
        if (::shutter.isInitialized) shutter.isEnabled = false
        try { session?.close() } catch (_: Exception) { }
        session = null
        camera?.close()
        camera = null
        images?.close()
        images = null
        previewSurface?.release()
        previewSurface = null
        opening = false
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) = openCamera()
    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) = transform()
    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        val interrupted = capturing
        closeCamera()
        if (interrupted && resumed && !isFinishing) complete(CameraMemory.Outcome(error = "capture_failed"))
        return true
    }
    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) { }
}
