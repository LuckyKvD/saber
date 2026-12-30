package com.adilhanney.saber

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.animation.LinearInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import java.io.File

/**
 * Das Telefon-Männchen: eine eigene Figur nur fürs Telefonieren, unabhängig von Drache und Animationsfiguren.
 * Die Bilder stecken nicht in der App: Feder legt die Bögen (3 × 2 Bilder, aus der verschlüsselten
 * Nextcloud-Ablage) als Dateien ab; ohne Figur passiert hier nichts.
 * Bogen „anruf“: Bild 1 = Anruf kommt, Bilder 2 bis 5 = läuft/telefoniert (Laufzyklus), Bild 6 = steht (Ruhe).
 * Bogen „szene“ (optional): sechs Bilder, die der Reihe nach gespielt werden, wenn das Männchen stehen bleibt.
 * Klingelt es, wippt die Figur oben mittig im Bild. Im Gespräch streift sie in Etappen über den ganzen Bildschirm
 * (zufällige Ziele, dazwischen kurze Pausen), verlässt ihn aber nie; jede zweite Pause spielt die Szene.
 * Größe: Schieberegler in den Einstellungen (Prozent der Bildschirmhöhe); die Figur bleibt unter Bild und Name; mit scale < 1 (Leiste über anderen Apps)
 * kleiner, aber nie winzig. Wird sie angetippt, rennt sie aus dem Bild und kommt nach 8 bis 15 Sekunden wieder.
 */
class PhoneFigureLayer(
    private val ctx: Context,
    private val parent: FrameLayout,
    private val scale: Float = 1f,
    /** Oberkante des erlaubten Bereichs: darüber stehen Bild und Name, die frei bleiben. */
    private val top: () -> Int = { 0 },
) {
    private val handler = Handler(Looper.getMainLooper())
    private val rnd = java.util.Random()
    private var frames: List<Bitmap>? = null
    private var scene: List<Bitmap>? = null
    private var restIndex = 1
    private var inScene = false
    private var stops = 0
    private var percent = 18
    private var loaded = false
    private var image: ImageView? = null
    private var mode = 0 // 0 aus, 1 klingelt, 2 Gespräch
    private var moving = false
    private var animator: ValueAnimator? = null
    private var step = 0
    private var posX = 0f
    private var posY = 0f
    private var bob = 0f
    private var fleeing = false

    /** Meldet Lage und Größe der Figur (für das Berührungsfenster über anderen Apps); sichtbar = antippbar. */
    var onMove: ((x: Int, y: Int, w: Int, h: Int, visible: Boolean) -> Unit)? = null

    private val cycle = object : Runnable {
        override fun run() {
            val f = frames ?: return
            val img = image ?: return
            if (mode == 0 || inScene) return
            step++
            val idx = when {
                mode == 1 && !fleeing -> 0
                moving -> 1 + step % 4
                else -> restIndex
            }
            img.setImageBitmap(f[idx.coerceAtMost(f.size - 1)])
            bob = if (mode == 1 || moving) (if (step % 2 == 0) 0f else -PhoneUi.dp(ctx, 5).toFloat()) else 0f
            applyPos()
            handler.postDelayed(this, if (fleeing) 110L else if (mode == 1) 450L else 330L)
        }
    }

    private val nextWalk = Runnable { nextTarget() }
    private val sceneSteps = ArrayList<Runnable>()

    fun update(ringing: Boolean, talking: Boolean) {
        val m = if (ringing) 1 else if (talking) 2 else 0
        if (m == mode) return
        mode = m
        stopAnimation()
        if (m == 0) {
            image?.visibility = View.GONE
            onMove?.invoke(0, 0, 0, 0, false)
            return
        }
        if (!ensureLoaded()) {
            mode = 0
            return
        }
        applySize()
        val (w, h) = size()
        val img = image ?: return
        img.scaleX = 1f
        if (m == 1) {
            posX = (areaW() - w) / 2f
            posY = top().toFloat()
        } else {
            posX = rnd.nextFloat() * maxOf(0f, areaW() - w.toFloat())
            posY = rnd.nextFloat() * maxOf(0f, areaH() - h.toFloat())
            handler.postDelayed(nextWalk, 1200)
        }
        img.visibility = View.VISIBLE
        applyPos()
        handler.post(cycle)
    }

    /** Angetippt: schnell zum näheren Seitenrand hinaus, später von dort wieder herein. */
    fun flee() {
        val img = image ?: return
        if (mode == 0 || fleeing || img.visibility != View.VISIBLE) return
        stopAnimation()
        fleeing = true
        moving = true
        val (w, _) = size()
        val right = posX + w / 2f > areaW() / 2f
        val x0 = posX
        val tx = if (right) areaW().toFloat() else -w.toFloat()
        img.scaleX = if (right) 1f else -1f
        animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 700
            interpolator = LinearInterpolator()
            addUpdateListener {
                posX = x0 + (tx - x0) * (it.animatedValue as Float)
                applyPos()
            }
            addListener(object : AnimatorListenerAdapter() {
                private var cancelled = false
                override fun onAnimationCancel(a: Animator) {
                    cancelled = true
                }

                override fun onAnimationEnd(a: Animator) {
                    if (cancelled) return
                    handler.removeCallbacks(cycle)
                    img.visibility = View.GONE
                    applyPos()
                    handler.postDelayed(comeBack, 8000L + rnd.nextInt(7000))
                }
            })
            start()
        }
        handler.post(cycle)
    }

    private val comeBack = Runnable {
        val img = image
        if (img != null && mode != 0) {
            val (w, _) = size()
            fleeing = false
            moving = false
            posX = if (mode == 1) (areaW() - w) / 2f else if (posX < 0) 0f else maxOf(0f, areaW() - w.toFloat())
            if (mode == 1) posY = top().toFloat()
            img.visibility = View.VISIBLE
            applyPos()
            handler.post(cycle)
            if (mode == 2) handler.postDelayed(nextWalk, 1200)
        }
    }

    fun stop() {
        mode = 0
        stopAnimation()
        image?.let { parent.removeView(it) }
        image = null
        frames?.forEach { it.recycle() }
        scene?.forEach { it.recycle() }
        frames = null
        scene = null
        loaded = false
    }

    private fun stopAnimation() {
        handler.removeCallbacks(cycle)
        handler.removeCallbacks(nextWalk)
        handler.removeCallbacks(comeBack)
        fleeing = false
        for (r in sceneSteps) handler.removeCallbacks(r)
        sceneSteps.clear()
        animator?.cancel()
        animator = null
        moving = false
        inScene = false
    }

    private fun areaW(): Int = if (parent.width > 0) parent.width else ctx.resources.displayMetrics.widthPixels

    private fun areaH(): Int = if (parent.height > 0) parent.height else ctx.resources.displayMetrics.heightPixels

    /** Figurgröße: Prozent der Höhe (mit scale < 1 kleiner, aber mindestens 10 %), nie größer als der Bildschirm. */
    private fun size(): Pair<Int, Int> {
        val f = frames!![0]
        var p = percent * scale
        if (scale < 1f) p = maxOf(p, 10f)
        var h = maxOf((areaH() * p / 100f).toInt(), PhoneUi.dp(ctx, 60))
        var w = (h * f.width.toFloat() / f.height).toInt()
        if (w > areaW()) {
            w = areaW()
            h = (w * f.height.toFloat() / f.width).toInt()
        }
        return Pair(w, h)
    }

    /** Größe aus der Einstellung (Prozent der Bildschirmhöhe, 8 bis 40), Standard 18. */
    private fun applySize() {
        percent = try {
            File(ctx.filesDir, "phone_figure_size_v2.txt").readText().trim().toInt().coerceIn(8, 40)
        } catch (_: Throwable) {
            18
        }
        val img = image ?: return
        val (w, h) = size()
        img.layoutParams = FrameLayout.LayoutParams(w, h, Gravity.TOP or Gravity.START)
    }

    /** Setzt die Figur an ihre Stelle; sie bleibt immer ganz im sichtbaren Bereich. */
    private fun applyPos() {
        val img = image ?: return
        val (w, h) = size()
        if (!fleeing) posX = posX.coerceIn(0f, maxOf(0f, areaW() - w.toFloat()))
        val low = maxOf(0f, areaH() - h.toFloat())
        posY = posY.coerceIn(minOf(top().toFloat(), low), low)
        img.translationX = posX
        img.translationY = posY + bob
        onMove?.invoke(posX.toInt(), posY.toInt(), w, h, !fleeing && img.visibility == View.VISIBLE)
    }

    /** Wählt ein zufälliges Ziel im Bild (nicht zu nah) und läuft dorthin. */
    private fun nextTarget() {
        val img = image ?: return
        if (mode != 2 || moving) return
        val (w, h) = size()
        val maxX = maxOf(0f, areaW() - w.toFloat())
        val maxY = maxOf(0f, areaH() - h.toFloat())
        val minDist = minOf(areaW(), areaH()) * 0.25f
        var tx = posX
        var ty = posY
        var tries = 0
        do {
            tx = rnd.nextFloat() * maxX
            val minY = minOf(top().toFloat(), maxY)
            ty = minY + rnd.nextFloat() * (maxY - minY)
            tries++
        } while (tries < 8 && Math.hypot((tx - posX).toDouble(), (ty - posY).toDouble()) < minDist)
        val dist = Math.hypot((tx - posX).toDouble(), (ty - posY).toDouble()).toFloat()
        if (Math.abs(tx - posX) > 4f) img.scaleX = if (tx > posX) 1f else -1f
        val ms = (dist / (areaW() * 0.13f) * 1000f).toLong().coerceIn(2500L, 9000L)
        val x0 = posX
        val y0 = posY
        moving = true
        animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = ms
            interpolator = LinearInterpolator()
            addUpdateListener {
                val t = it.animatedValue as Float
                posX = x0 + (tx - x0) * t
                posY = y0 + (ty - y0) * t
                applyPos()
            }
            addListener(object : AnimatorListenerAdapter() {
                private var cancelled = false
                override fun onAnimationCancel(a: Animator) {
                    cancelled = true
                }

                override fun onAnimationEnd(a: Animator) {
                    if (cancelled || mode != 2) return
                    moving = false
                    stops++
                    if (scene != null && stops % 2 == 0) playScene { rest() } else rest()
                }
            })
            start()
        }
    }

    /** Kurze Pause im Stehen, dann das nächste Ziel. */
    private fun rest() {
        if (mode == 2) handler.postDelayed(nextWalk, 1500L + rnd.nextInt(2500))
    }

    /** Das Männchen steht und spielt die sechs Bilder des Bogens „szene“ nacheinander. */
    private fun playScene(done: () -> Unit) {
        val sc = scene
        val img = image
        if (sc == null || img == null) {
            done()
            return
        }
        inScene = true
        bob = 0f
        applyPos()
        var t = 0L
        for (i in sc.indices) {
            val r = Runnable {
                if (mode == 2) img.setImageBitmap(sc[i])
            }
            sceneSteps.add(r)
            handler.postDelayed(r, t)
            t += 1100
        }
        val end = Runnable {
            inScene = false
            if (mode == 2) {
                handler.post(cycle)
                done()
            }
        }
        sceneSteps.add(end)
        handler.postDelayed(end, t)
    }

    private fun ensureLoaded(): Boolean {
        if (loaded) return frames != null
        loaded = true
        try {
            val a = readSheet("phone_figure_anruf.img") ?: return false
            val b = readSheet("phone_figure_szene.img")
            // Alle Bilder (beide Bögen) auf gleiche Größe bringen, damit die Figur nicht springt.
            val all = a + (b ?: emptyList())
            val mw = all.maxOf { it.width }
            val mh = all.maxOf { it.height }
            fun norm(list: List<Bitmap>) = list.map { bm ->
                val out = Bitmap.createBitmap(mw, mh, Bitmap.Config.ARGB_8888)
                android.graphics.Canvas(out).drawBitmap(bm, (mw - bm.width) / 2f, (mh - bm.height).toFloat(), null)
                bm.recycle()
                out
            }
            frames = norm(a)
            scene = b?.let { norm(it) }
            // Bild 6 = Ruhe; ist es leer (Bogen mit weniger Bildern), steht die Figur im Laufbild 2.
            restIndex = if (frames!!.size > 5 && !isBlank(frames!![5])) 5 else 1
            val img = ImageView(ctx).apply {
                scaleType = ImageView.ScaleType.FIT_CENTER
                isClickable = false
                visibility = View.GONE
            }
            val (w, h) = size()
            // Antippen verscheucht (wirkt nur, wo das Fenster Berührungen annimmt, also im Anrufbildschirm).
            img.setOnTouchListener { _, e ->
                if (e.actionMasked == android.view.MotionEvent.ACTION_DOWN) flee()
                true
            }
            parent.addView(img, FrameLayout.LayoutParams(w, h, Gravity.TOP or Gravity.START))
            image = img
            return true
        } catch (_: Throwable) {
            frames = null
            scene = null
            return false
        }
    }

    private fun isBlank(b: Bitmap): Boolean {
        val px = IntArray(b.width * b.height)
        b.getPixels(px, 0, b.width, 0, 0, b.width, b.height)
        return px.none { (it ushr 24) > 20 }
    }

    /** Liest einen Bogen (3 × 2 Bilder), macht weiße Hintergründe durchsichtig und schneidet jedes Bild zu. */
    private fun readSheet(name: String): List<Bitmap>? {
        val f = File(ctx.filesDir, name)
        if (!f.exists()) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, bounds)
        var sample = 1
        while (bounds.outWidth / sample > 1300) sample *= 2
        val sheet = BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
        val cw = sheet.width / 3
        val ch = sheet.height / 2
        val list = ArrayList<Bitmap>()
        for (r in 0 until 2) {
            for (c in 0 until 3) {
                val cell = Bitmap.createBitmap(sheet, c * cw, r * ch, cw, ch).copy(Bitmap.Config.ARGB_8888, true)
                clearBackground(cell)
                list.add(trim(cell))
            }
        }
        sheet.recycle()
        return list
    }

    /** Hat der Bogen einen weißen (undurchsichtigen) Hintergrund, wird er von den Rändern her durchsichtig gemacht. */
    private fun clearBackground(b: Bitmap) {
        val w = b.width
        val h = b.height
        val px = IntArray(w * h)
        b.getPixels(px, 0, w, 0, 0, w, h)
        if ((px[0] ushr 24) < 250) return
        val bg = px[0]
        fun near(p: Int): Boolean {
            val dr = Math.abs(((p shr 16) and 255) - ((bg shr 16) and 255))
            val dg = Math.abs(((p shr 8) and 255) - ((bg shr 8) and 255))
            val db = Math.abs((p and 255) - (bg and 255))
            return dr < 28 && dg < 28 && db < 28
        }
        val queue = IntArray(w * h)
        var head = 0
        var tail = 0
        val seen = BooleanArray(w * h)
        fun push(i: Int) {
            if (!seen[i] && near(px[i])) {
                seen[i] = true
                queue[tail++] = i
            }
        }
        for (x in 0 until w) {
            push(x)
            push((h - 1) * w + x)
        }
        for (y in 0 until h) {
            push(y * w)
            push(y * w + w - 1)
        }
        while (head < tail) {
            val i = queue[head++]
            px[i] = 0
            val x = i % w
            if (x > 0) push(i - 1)
            if (x < w - 1) push(i + 1)
            if (i >= w) push(i - w)
            if (i < w * (h - 1)) push(i + w)
        }
        b.setPixels(px, 0, w, 0, 0, w, h)
    }

    /** Schneidet den durchsichtigen Rand ab, damit die Füße unten am Rand stehen. */
    private fun trim(b: Bitmap): Bitmap {
        val w = b.width
        val h = b.height
        val px = IntArray(w * h)
        b.getPixels(px, 0, w, 0, 0, w, h)
        var minX = w
        var minY = h
        var maxX = -1
        var maxY = -1
        for (y in 0 until h) {
            for (x in 0 until w) {
                if ((px[y * w + x] ushr 24) > 20) {
                    if (x < minX) minX = x
                    if (x > maxX) maxX = x
                    if (y < minY) minY = y
                    if (y > maxY) maxY = y
                }
            }
        }
        if (maxX < 0) return b
        val out = Bitmap.createBitmap(b, minX, minY, maxX - minX + 1, maxY - minY + 1)
        if (out !== b) b.recycle()
        return out
    }
}
