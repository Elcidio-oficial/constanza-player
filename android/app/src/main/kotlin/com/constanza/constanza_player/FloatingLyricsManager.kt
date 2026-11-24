package com.constanza.constanza_player

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

/**
 * Letra flutuante: a linha cantada (e a seguinte, e a tradução do
 * utilizador) num cartão por cima de qualquer app.
 *
 * - Expandido: cartão com a letra; arrasta-se para qualquer lado.
 * - Minimizado: uma bolha ♪ que se arrasta; um toque volta a expandir.
 * - Transparência: botão ◐ no cartão (ciclo) e controlo na app.
 *
 * As vistas são criadas em código, sem layout XML nem drawables: nada
 * que o encolhimento de recursos do release possa remover (um recurso
 * em falta fazia a app fechar — ver keep.xml).
 *
 * O Dart só envia uma mensagem quando a LINHA muda ([update]); aqui não há
 * relógio nem sondagem.
 */
object FloatingLyricsManager {

    private const val PREFS = "constanza_floating_lyrics"
    private const val K_X = "x"
    private const val K_Y = "y"
    private const val K_MIN = "minimized"
    private val OPACITY_STEPS = floatArrayOf(1f, 0.85f, 0.7f, 0.5f, 0.3f)

    private var root: FrameLayout? = null
    private var wm: WindowManager? = null
    private var lp: WindowManager.LayoutParams? = null
    private var card: LinearLayout? = null
    private var bubble: TextView? = null
    private var titleView: TextView? = null
    private var curView: TextView? = null
    private var curTrView: TextView? = null
    private var nextView: TextView? = null
    private var nextTrView: TextView? = null

    private var opacity = 0.85f
    private var minimized = false
    private var lastCur: String? = null

    val isShowing: Boolean get() = root != null

    fun show(ctx: Context, initialOpacity: Float): Boolean {
        if (!FloatingPlayerManager.canDraw(ctx)) return false
        opacity = initialOpacity.coerceIn(0.3f, 1f)
        if (isShowing) {
            applyOpacity()
            return true
        }
        val w = ctx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return false
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        minimized = prefs.getBoolean(K_MIN, false)

        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            // Recebe toques só no próprio cartão; o resto passa para a app
            // por baixo. Nunca rouba o teclado.
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = prefs.getInt(K_X, dp(ctx, 16))
            y = prefs.getInt(K_Y, dp(ctx, 96))
        }

        val container = FrameLayout(ctx)
        val c = buildCard(ctx)
        val b = buildBubble(ctx)
        container.addView(c)
        container.addView(b)
        card = c
        bubble = b

        try {
            w.addView(container, params)
        } catch (_: Exception) {
            clearRefs()
            return false
        }
        root = container
        wm = w
        lp = params
        wireDrag(ctx, c, isBubble = false)
        wireDrag(ctx, b, isBubble = true)
        applyMode()
        applyOpacity()
        return true
    }

    fun hide() {
        val r = root
        val w = wm
        if (r != null && w != null) {
            try { w.removeView(r) } catch (_: Exception) {}
        }
        clearRefs()
    }

    fun setOpacity(value: Float) {
        opacity = value.coerceIn(0.3f, 1f)
        applyOpacity()
    }

    fun update(cur: String, next: String, curTr: String?, nextTr: String?, title: String) {
        if (!isShowing) return
        titleView?.text = title
        val noLyrics = cur.isBlank() && next.isBlank()
        val curText = if (noLyrics) "♪  $title" else cur
        curView?.apply {
            text = curText
            alpha = if (noLyrics) 0.7f else 1f
            // Linha nova entra com um fade curto (não a cada update repetido).
            if (curText != lastCur && !noLyrics) {
                alpha = 0f
                animate().alpha(1f).setDuration(220).start()
            }
        }
        lastCur = curText
        setOptional(curTrView, curTr)
        setOptional(nextView, next.ifBlank { null })
        setOptional(nextTrView, nextTr)
    }

    // ── Construção ──────────────────────────────────────────────────

    private fun buildCard(ctx: Context): LinearLayout {
        val pad = dp(ctx, 14)
        val maxW = ctx.resources.displayMetrics.widthPixels - dp(ctx, 32)
        val card = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, dp(ctx, 6), pad, pad)
            layoutParams = FrameLayout.LayoutParams(maxW, ViewGroup.LayoutParams.WRAP_CONTENT)
            background = GradientDrawable().apply { cornerRadius = dp(ctx, 22).toFloat() }
        }

        val header = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        titleView = text(ctx, 12f, 0.6f).apply {
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        header.addView(titleView)
        header.addView(iconButton(ctx, "◐", "Transparência") { cycleOpacity(ctx) })
        header.addView(iconButton(ctx, "–", "Minimizar") { setMinimized(ctx, true) })
        header.addView(iconButton(ctx, "×", "Fechar") {
            hide()
            notifyDart("onClosed", null)
        })
        card.addView(header)

        curView = text(ctx, 21f, 1f).apply {
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 3
            ellipsize = TextUtils.TruncateAt.END
        }
        curTrView = text(ctx, 15f, 0.85f).apply {
            setTypeface(typeface, Typeface.ITALIC)
            setTextColor(Color.rgb(255, 214, 150))
            maxLines = 2
        }
        nextView = text(ctx, 15f, 0.55f).apply {
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            setPadding(0, dp(ctx, 8), 0, 0)
        }
        nextTrView = text(ctx, 13f, 0.45f).apply {
            setTypeface(typeface, Typeface.ITALIC)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        card.addView(curView)
        card.addView(curTrView)
        card.addView(nextView)
        card.addView(nextTrView)
        return card
    }

    private fun buildBubble(ctx: Context): TextView {
        val size = dp(ctx, 52)
        return TextView(ctx).apply {
            text = "♪"
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
            layoutParams = FrameLayout.LayoutParams(size, size)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL }
            contentDescription = "Letra flutuante"
        }
    }

    private fun text(ctx: Context, sp: Float, alpha: Float) = TextView(ctx).apply {
        setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
        setTextColor(Color.argb((alpha * 255).toInt(), 255, 255, 255))
        // Sombra: legível mesmo com o cartão muito transparente sobre
        // fundos claros.
        setShadowLayer(dp(ctx, 3).toFloat(), 0f, dp(ctx, 1).toFloat(), Color.argb(170, 0, 0, 0))
        setLineSpacing(0f, 1.1f)
    }

    private fun iconButton(ctx: Context, glyph: String, desc: String, onTap: () -> Unit) =
        TextView(ctx).apply {
            text = glyph
            gravity = Gravity.CENTER
            contentDescription = desc
            setTextColor(Color.argb(200, 255, 255, 255))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            // 40 dp: área de toque confortável mesmo com o glifo pequeno.
            layoutParams = LinearLayout.LayoutParams(dp(ctx, 40), dp(ctx, 40))
            setOnClickListener { onTap() }
        }

    private fun setOptional(v: TextView?, s: String?) {
        v ?: return
        if (s.isNullOrBlank()) {
            v.visibility = View.GONE
        } else {
            v.text = s
            v.visibility = View.VISIBLE
        }
    }

    // ── Estado ──────────────────────────────────────────────────────

    private fun applyMode() {
        card?.visibility = if (minimized) View.GONE else View.VISIBLE
        bubble?.visibility = if (minimized) View.VISIBLE else View.GONE
    }

    private fun applyOpacity() {
        // O fundo segue a opacidade; o texto fica sempre opaco (legível).
        val a = (opacity * 0.82f * 255).toInt().coerceIn(0, 255)
        (card?.background as? GradientDrawable)?.setColor(Color.argb(a, 12, 12, 16))
        (bubble?.background as? GradientDrawable)?.setColor(
            Color.argb((opacity * 230).toInt().coerceIn(60, 255), 12, 12, 16)
        )
    }

    private fun cycleOpacity(ctx: Context) {
        val i = OPACITY_STEPS.indexOfFirst { abs(it - opacity) < 0.05f }
        opacity = OPACITY_STEPS[(i + 1) % OPACITY_STEPS.size]
        applyOpacity()
        notifyDart("onOpacity", opacity.toDouble())
    }

    private fun setMinimized(ctx: Context, value: Boolean) {
        minimized = value
        applyMode()
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(K_MIN, value).apply()
    }

    /** Arrastar move a janela; um toque sem mover (só na bolha) expande. */
    @SuppressLint("ClickableViewAccessibility")
    private fun wireDrag(ctx: Context, v: View, isBubble: Boolean) {
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var moved = false
        val slop = dp(ctx, 6)
        v.setOnTouchListener { _, ev ->
            val params = lp ?: return@setOnTouchListener false
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = ev.rawX
                    downY = ev.rawY
                    startX = params.x
                    startY = params.y
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (ev.rawX - downX).toInt()
                    val dy = (ev.rawY - downY).toInt()
                    if (moved || abs(dx) > slop || abs(dy) > slop) {
                        moved = true
                        // Nunca sai do ecrã (nem pela direita/baixo).
                        val dm = ctx.resources.displayMetrics
                        params.x = (startX + dx).coerceIn(0, maxOf(0, dm.widthPixels - v.width))
                        params.y = (startY + dy).coerceIn(0, maxOf(0, dm.heightPixels - v.height))
                        try { wm?.updateViewLayout(root, params) } catch (_: Exception) {}
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (moved) {
                        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                            .putInt(K_X, params.x).putInt(K_Y, params.y).apply()
                    } else if (isBubble) {
                        setMinimized(ctx, false)
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun notifyDart(method: String, arg: Any?) {
        val engine = FlutterEngineCache.getInstance().get(WidgetConstants.FLUTTER_ENGINE_ID) ?: return
        try {
            MethodChannel(engine.dartExecutor.binaryMessenger, WidgetConstants.FLOATING_LYRICS_CHANNEL)
                .invokeMethod(method, arg)
        } catch (_: Exception) {}
    }

    private fun clearRefs() {
        root = null
        wm = null
        lp = null
        card = null
        bubble = null
        titleView = null
        curView = null
        curTrView = null
        nextView = null
        nextTrView = null
        lastCur = null
    }

    private fun dp(ctx: Context, value: Int): Int =
        (value * ctx.resources.displayMetrics.density).toInt()
}
