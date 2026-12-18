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
 * Das Telefon-Männchen auf dem Anrufbildschirm: eine eigene Figur nur fürs Telefonieren, unabhängig von Drache und
 * Animationsfiguren. Die Bilder stecken nicht in der App: Feder legt die Bögen (3 × 2 Bilder, aus der verschlüsselten
 * Nextcloud-Ablage) als Dateien ab; ohne Figur passiert hier nichts.
 * Bogen „anruf“: Bild 1 = Anruf kommt, Bilder 2 bis 5 = telefoniert (Laufzyklus), Bild 6 = Ruhe.
 * Bogen „szene“ (optional): sechs Bilder, die der Reihe nach gespielt werden, wenn das Männchen mitten im Lauf anhält.
 * Klingelt es, wippt die Figur unten in der Mitte. Im Gespräch läuft sie groß über den Bildschirm (Größe per
 * Schieberegler in den Einstellungen), wartet etwa 40 Sekunden und läuft zurück; jeder zweite Lauf hat die Szene.
 * Berührungen gehen durch sie hindurch.
 */
class PhoneFigureLayer(private val ctx: Context, private val parent: FrameLayout) {
    private val handler = Handler(Looper.getMainLooper())
    private var frames: List<Bitmap>? = null
    private var scene: List<Bitmap>? = null
    private var inScene = false
    private var crossings = 0
    private var percent = 42
    private var loaded = false
    private var image: ImageView? = null
    private var mode = 0 // 0 aus, 1 klingelt, 2 Gespräch
    private var walking = false
    private var rightward = true
    private var animator: ValueAnimator? = null
    private var step = 0

    private val cycle = object : Runnable {
        override fun run() {
            val f = frames ?: return
            val img = image ?: return
            if (mode == 0 || inScene) return
            step++
            val idx = if (mode == 1) 0 else 1 + step % 4
            img.setImageBitmap(f[idx.coerceAtMost(f.size - 1)])
            img.translationY = if (step % 2 == 0) 0f else -PhoneUi.dp(ctx, 5).toFloat()
            handler.postDelayed(this, if (mode == 1) 450L else 330L)
        }
    }

    private val nextWalk = Runnable { startWalk() }
    private val sceneSteps = ArrayList<Runnable>()

    fun update(ringing: Boolean, talking: Boolean) {
        val m = if (ringing) 1 else if (talking) 2 else 0
        if (m == mode) return
        mode = m
        stopAnimation()
        if (m == 0) {
            image?.visibility = View.GONE
            return
        }
        if (!ensureLoaded()) {
            mode = 0
            return
        }
        applySize()
        handler.post(cycle)
        if (m == 1) placeCentered() else startWalk()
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
        for (r in sceneSteps) handler.removeCallbacks(r)
        sceneSteps.clear()
        animator?.cancel()
        animator = null
        walking = false
        inScene = false
    }

    private fun size(): Pair<Int, Int> {
        val m = ctx.resources.displayMetrics
        val f = frames!![0]
        val h = (m.heightPixels * percent / 100f).toInt()
        return Pair((h * f.width.toFloat() / f.height).toInt(), h)
    }

    /** Größe aus der Einstellung (Prozent der Bildschirmhöhe, 20 bis 80), Standard 42. */
    private fun applySize() {
        percent = try {
            File(ctx.filesDir, "phone_figure_size.txt").readText().trim().toInt().coerceIn(20, 80)
        } catch (_: Throwable) {
            42
        }
        val img = image ?: return
        val (w, h) = size()
        img.layoutParams = FrameLayout.LayoutParams(w, h, Gravity.BOTTOM or Gravity.START)
    }

    private fun placeCentered() {
        val img = image ?: return
        val (w, _) = size()
        img.scaleX = 1f
        img.translationX = (ctx.resources.displayMetrics.widthPixels - w) / 2f
        img.visibility = View.VISIBLE
    }

    private fun startWalk() {
        val img = image ?: return
        if (mode != 2 || walking) return
        walking = true
        crossings++
        val (w, _) = size()
        val sw = ctx.resources.displayMetrics.widthPixels.toFloat()
        rightward = !rightward
        img.scaleX = if (rightward) 1f else -1f
        img.visibility = View.VISIBLE
        val from = if (rightward) -w.toFloat() else sw
        val to = if (rightward) sw else -w.toFloat()
        val withScene = scene != null && crossings % 2 == 0
        if (!withScene) {
            walk(from, to, 12000) { finishCrossing() }
        } else {
            val mid = from + (to - from) * 0.5f
            walk(from, mid, 6000) {
                playScene {
                    walk(mid, to, 6000) { finishCrossing() }
                }
            }
        }
    }

    private fun finishCrossing() {
        walking = false
        image?.visibility = View.GONE
        if (mode == 2) handler.postDelayed(nextWalk, 40_000)
    }

    private fun walk(from: Float, to: Float, ms: Long, done: () -> Unit) {
        val img = image ?: return
        animator = ValueAnimator.ofFloat(from, to).apply {
            duration = ms
            interpolator = LinearInterpolator()
            addUpdateListener { img.translationX = it.animatedValue as Float }
            addListener(object : AnimatorListenerAdapter() {
                private var cancelled = false
                override fun onAnimationCancel(a: Animator) {
                    cancelled = true
                }

                override fun onAnimationEnd(a: Animator) {
                    if (!cancelled && mode == 2) done()
                }
            })
            start()
        }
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
        img.translationY = 0f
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
            val img = ImageView(ctx).apply {
                scaleType = ImageView.ScaleType.FIT_CENTER
                isClickable = false
                visibility = View.GONE
            }
            val (w, h) = size()
            parent.addView(img, FrameLayout.LayoutParams(w, h, Gravity.BOTTOM or Gravity.START))
            image = img
            return true
        } catch (_: Throwable) {
            frames = null
            scene = null
            return false
        }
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
