package com.constanza.constanza_player

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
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
    private const val K_W = "width"
    private const val K_H = "height"
    private const val K_SCALE = "text_scale"
    private const val FIXED_OPACITY = 0.85f

    /** Sem toques durante este tempo, o cartão some e fica só a letra. */
    private const val IDLE_MS = 7_000L
    private const val MIN_SCALE = 0.8f
    private const val MAX_SCALE = 1.8f

    private val handler = Handler(Looper.getMainLooper())
    private val goIdle = Runnable { setIdle(true) }
    private var idle = false
    private var header: View? = null
    private var footer: View? = null
    private var textScale = 1f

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
    private var lyricsScroll: ScrollView? = null
    private var beforeBlock: LinearLayout? = null
    private var afterBlock: LinearLayout? = null
    private var lastBefore: List<String> = emptyList()
    private var lastAfter: List<String> = emptyList()

    private var opacity = 0.85f
    private var minimized = false
    private var lastCur: String? = null

    val isShowing: Boolean get() = root != null

    fun show(ctx: Context, initialOpacity: Float): Boolean {
        if (!FloatingPlayerManager.canDraw(ctx)) return false
        // Opacidade fixa: a transparência é automática (60 s sem toques).
        // O parâmetro fica por compatibilidade com o canal.
        opacity = FIXED_OPACITY
        if (isShowing) {
            applyOpacity()
            return true
        }
        val w = ctx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return false
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        minimized = prefs.getBoolean(K_MIN, false)
        textScale = prefs.getFloat(K_SCALE, 1f).coerceIn(MIN_SCALE, MAX_SCALE)
        idle = false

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
        applyTextScale()
        applyOpacity()
        wake()
        return true
    }

    fun hide() {
        handler.removeCallbacks(goIdle)
        val r = root
        val w = wm
        if (r != null && w != null) {
            try { w.removeView(r) } catch (_: Exception) {}
        }
        clearRefs()
    }

    @Suppress("UNUSED_PARAMETER")
    fun setOpacity(value: Float) {
        // Já não é regulável (ver [show]).
    }

    fun update(
        cur: String,
        next: String,
        curTr: String?,
        nextTr: String?,
        title: String,
        before: List<String> = emptyList(),
        after: List<String> = emptyList(),
    ) {
        if (!isShowing) return
        lastBefore = before
        lastAfter = after
        fillExtras()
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
        focusCurrent()
    }

    /** Rola para a linha cantada ficar no terço de cima da área de letra. */
    private fun focusCurrent(smooth: Boolean = true) {
        val s = lyricsScroll ?: return
        s.post {
            val cur = curView ?: return@post
            val target = (cur.top - (s.height - cur.height) / 3).coerceAtLeast(0)
            if (smooth) s.smoothScrollTo(0, target) else s.scrollTo(0, target)
        }
    }

    // ── Construção ──────────────────────────────────────────────────

    private fun buildCard(ctx: Context): LinearLayout {
        val pad = dp(ctx, 14)
        val savedW = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(K_W, 0)
        val width = if (savedW > 0) clampWidth(ctx, savedW) else maxWidth(ctx)
        val savedH = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(K_H, 0)
        val height = if (savedH > 0) clampHeight(ctx, savedH) else ViewGroup.LayoutParams.WRAP_CONTENT
        val card = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, dp(ctx, 6), pad, 0)
            layoutParams = FrameLayout.LayoutParams(width, height)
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
        header.addView(iconButton(ctx, "A−", "Letra mais pequena", 14f) { stepScale(ctx, -0.1f) })
        header.addView(iconButton(ctx, "A+", "Letra maior", 14f) { stepScale(ctx, 0.1f) })
        header.addView(iconButton(ctx, "–", "Minimizar") { setMinimized(ctx, true) })
        header.addView(iconButton(ctx, "×", "Fechar") {
            hide()
            notifyDart("onClosed", null)
        })
        card.addView(header)
        this.header = header

        curView = text(ctx, 21f, 1f).apply {
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 6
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
        // Linhas extra (anteriores e seguintes): só com altura fixa, para o
        // cartão ficar cheio de letra em vez de espaço vazio. O que não
        // cabe é cortado em baixo.
        beforeBlock = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        afterBlock = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        val lyricsBlock = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.TOP
            addView(beforeBlock)
            addView(curView)
            addView(curTrView)
            addView(nextView)
            addView(nextTrView)
            addView(afterBlock)
        }
        // Rolagem só programática: mantém a linha cantada sempre visível
        // (nunca cortada pelas linhas anteriores ou pela pega). Não aceita
        // toques, para o arrastar do cartão continuar a funcionar.
        val scroll = object : ScrollView(ctx) {
            override fun onInterceptTouchEvent(ev: MotionEvent?) = false
            @SuppressLint("ClickableViewAccessibility")
            override fun onTouchEvent(ev: MotionEvent?) = false
        }.apply {
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            isFillViewport = true
            addView(lyricsBlock)
        }
        lyricsScroll = scroll
        card.addView(scroll, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f,
        ))

        // Pega de redimensionar no canto inferior direito.
        val grip = TextView(ctx).apply {
            text = "◢"
            gravity = Gravity.END or Gravity.BOTTOM
            contentDescription = "Redimensionar"
            setTextColor(Color.argb(150, 255, 255, 255))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setPadding(dp(ctx, 12), dp(ctx, 4), dp(ctx, 2), dp(ctx, 6))
        }
        val gripRow = FrameLayout(ctx).apply {
            addView(grip, FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.END,
            ))
        }
        card.addView(gripRow, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ))
        footer = gripRow
        wireResize(ctx, grip, card)
        return card
    }

    private fun maxWidth(ctx: Context) =
        ctx.resources.displayMetrics.widthPixels - dp(ctx, 16)

    private fun clampWidth(ctx: Context, w: Int) =
        w.coerceIn(minOf(dp(ctx, 260), maxWidth(ctx)), maxWidth(ctx))

    private fun clampHeight(ctx: Context, h: Int) =
        h.coerceIn(dp(ctx, 120), (ctx.resources.displayMetrics.heightPixels * 0.7f).toInt())

    /** Arrastar a pega muda a largura e a altura do cartão. */
    @SuppressLint("ClickableViewAccessibility")
    private fun wireResize(ctx: Context, grip: View, card: View) {
        var downX = 0f
        var downY = 0f
        var startW = 0
        var startH = 0
        grip.setOnTouchListener { _, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    wake()
                    downX = ev.rawX
                    downY = ev.rawY
                    startW = card.width
                    startH = card.height
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val params = lp
                    val dm = ctx.resources.displayMetrics
                    // Não deixa o cartão passar da borda direita nem da de baixo.
                    val roomW = dm.widthPixels - (params?.x ?: 0)
                    val roomH = dm.heightPixels - (params?.y ?: 0)
                    val w = clampWidth(ctx, startW + (ev.rawX - downX).toInt()).coerceAtMost(roomW)
                    val h = clampHeight(ctx, startH + (ev.rawY - downY).toInt()).coerceAtMost(roomH)
                    card.layoutParams = card.layoutParams.apply {
                        width = w
                        height = h
                    }
                    try { wm?.updateViewLayout(root, params) } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    fillExtras()
                    focusCurrent(smooth = false)
                    ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                        .putInt(K_W, card.layoutParams.width)
                        .putInt(K_H, card.layoutParams.height).apply()
                    wake()
                    true
                }
                else -> false
            }
        }
    }

    private fun stepScale(ctx: Context, delta: Float) {
        textScale = ((textScale + delta) * 10).let { Math.round(it) / 10f }
            .coerceIn(MIN_SCALE, MAX_SCALE)
        applyTextScale()
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putFloat(K_SCALE, textScale).apply()
    }

    /** Preenche as linhas extra; com altura automática ficam vazias. */
    private fun fillExtras() {
        val c = card ?: return
        val fixed = (c.layoutParams?.height ?: 0) > 0
        val ctx = c.context
        fun fill(block: LinearLayout?, lines: List<String>, alpha: Float, topPad: Int) {
            block ?: return
            block.removeAllViews()
            if (!fixed) return
            for (s in lines) {
                if (s.isBlank()) continue
                block.addView(text(ctx, 15f * textScale, alpha).apply {
                    text = s
                    setPadding(0, dp(ctx, topPad), 0, 0)
                })
            }
        }
        fill(beforeBlock, lastBefore, 0.4f, 0)
        fill(afterBlock, lastAfter, 0.45f, 6)
        beforeBlock?.setPadding(0, 0, 0, if ((beforeBlock?.childCount ?: 0) > 0) dp(ctx, 8) else 0)
    }

    private fun applyTextScale() {
        fillExtras()
        curView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, 21f * textScale)
        curTrView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f * textScale)
        nextView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f * textScale)
        nextTrView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f * textScale)
        focusCurrent(smooth = false)
    }

    /** Qualquer toque: volta o cartão completo e reinicia a contagem de 60 s. */
    private fun wake() {
        handler.removeCallbacks(goIdle)
        if (idle) setIdle(false)
        if (isShowing) handler.postDelayed(goIdle, IDLE_MS)
    }

    /**
     * Em repouso o fundo e os botões somem: fica só a letra (com sombra,
     * legível sobre qualquer app). A bolha fica quase transparente.
     */
    private fun setIdle(value: Boolean) {
        if (!isShowing) return
        idle = value
        val chrome = if (value) 0f else 1f
        header?.animate()?.alpha(chrome)?.setDuration(400)?.start()
        footer?.animate()?.alpha(chrome)?.setDuration(400)?.start()
        bubble?.animate()?.alpha(if (value) 0.35f else 1f)?.setDuration(400)?.start()
        applyOpacity()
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

    private fun iconButton(
        ctx: Context,
        glyph: String,
        desc: String,
        sp: Float = 18f,
        onTap: () -> Unit,
    ) =
        TextView(ctx).apply {
            text = glyph
            gravity = Gravity.CENTER
            contentDescription = desc
            setTextColor(Color.argb(200, 255, 255, 255))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
            // 36 dp: área de toque confortável mesmo com o glifo pequeno.
            layoutParams = LinearLayout.LayoutParams(dp(ctx, 36), dp(ctx, 40))
            setOnClickListener {
                wake()
                onTap()
            }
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
        val a = if (idle) 0 else (opacity * 0.82f * 255).toInt().coerceIn(0, 255)
        (card?.background as? GradientDrawable)?.setColor(Color.argb(a, 12, 12, 16))
        (bubble?.background as? GradientDrawable)?.setColor(
            Color.argb((opacity * 230).toInt().coerceIn(60, 255), 12, 12, 16)
        )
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
                    wake()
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
        beforeBlock = null
        afterBlock = null
        lyricsScroll = null
        header = null
        footer = null
        idle = false
        lastCur = null
    }

    private fun dp(ctx: Context, value: Int): Int =
        (value * ctx.resources.displayMetrics.density).toInt()
}
