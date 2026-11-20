package com.constanza.constanza_player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.KeyEvent
import android.widget.RemoteViews
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

abstract class BaseWidgetProvider : AppWidgetProvider() {

    abstract val layoutRes: Int
    abstract val providerClass: Class<*>

    /** Fração do tamanho da arte usada como raio de canto. 0.5 = circular.
     *  No Android 12+ a moldura do layout (clipToOutline) já arredonda a capa;
     *  antes disso o recorte tem de vir no próprio bitmap. */
    protected open val artworkRadiusFraction: Float =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) 0f else 0.12f

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            updateWidget(context, appWidgetManager, id)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            WidgetConstants.ACTION_PREV       -> mediaAction(context, "previous", KeyEvent.KEYCODE_MEDIA_PREVIOUS)
            WidgetConstants.ACTION_PLAY_PAUSE -> mediaAction(context, "playPause", KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            WidgetConstants.ACTION_NEXT       -> mediaAction(context, "next", KeyEvent.KEYCODE_MEDIA_NEXT)
            WidgetConstants.ACTION_TOGGLE_FAV -> {
                // Só optimistic-update se o engine estiver vivo. Caso contrário,
                // o estado real não vai mudar e teríamos um "ghost state" no widget.
                if (invokeFlutter(context, "toggleFavorite")) {
                    val prefs = context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
                    val cur = prefs.getBoolean(WidgetConstants.KEY_IS_FAVORITE, false)
                    prefs.edit().putBoolean(WidgetConstants.KEY_IS_FAVORITE, !cur).apply()
                    refreshAllProviders(context)
                }
            }
            WidgetConstants.ACTION_TOGGLE_REPEAT -> {
                if (invokeFlutter(context, "cycleRepeatMode")) {
                    val prefs = context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
                    val cur = prefs.getInt(WidgetConstants.KEY_REPEAT_MODE, 0)
                    prefs.edit().putInt(WidgetConstants.KEY_REPEAT_MODE, (cur + 1) % 3).apply()
                    refreshAllProviders(context)
                }
            }
            WidgetConstants.ACTION_OPEN_SEARCH       -> openApp(context, "/search")
            WidgetConstants.ACTION_OPEN_QUEUE        -> openApp(context, "/queue")
            WidgetConstants.ACTION_OPEN_PLAYLISTS    -> openApp(context, "/playlists")
            WidgetConstants.ACTION_OPEN_SETTINGS     -> openApp(context, "/settings")
            WidgetConstants.ACTION_OPEN_NOW_PLAYING  -> openApp(context, "/now-playing")
            WidgetConstants.ACTION_OPEN_SLEEP_TIMER  -> openApp(context, "/sleep-timer")
            WidgetConstants.ACTION_OPEN_LYRICS       -> openApp(context, "/lyrics")
        }
    }

    protected fun updateWidget(context: Context, mgr: AppWidgetManager, widgetId: Int) {
        val prefs = context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
        val title      = prefs.getString(WidgetConstants.KEY_TITLE, null)
            ?: context.getString(R.string.widget_default_title)
        val artist     = prefs.getString(WidgetConstants.KEY_ARTIST, null)
            ?: context.getString(R.string.widget_default_artist)
        val isPlaying  = prefs.getBoolean(WidgetConstants.KEY_IS_PLAYING, false)
        val artPath    = prefs.getString(WidgetConstants.KEY_ARTWORK_PATH, null)
        val isFavorite = prefs.getBoolean(WidgetConstants.KEY_IS_FAVORITE, false)
        val repeatMode = prefs.getInt(WidgetConstants.KEY_REPEAT_MODE, 0)

        val artwork = artPath?.let { loadRoundedBitmap(it, artworkRadiusFraction) }
        val playPauseRes = if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play

        bindViews(context, mgr, widgetId, title, artist, isPlaying, artwork, playPauseRes, isFavorite, repeatMode)
    }

    /** Subclasses bind RemoteViews for their specific layout. */
    abstract fun bindViews(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        title: String,
        artist: String,
        isPlaying: Boolean,
        artwork: Bitmap?,
        playPauseRes: Int,
        isFavorite: Boolean,
        repeatMode: Int,
    )

    override fun onAppWidgetOptionsChanged(
        context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle,
    ) {
        // Antes do Android 12 o layout compacto é escolhido aqui, pela largura atual.
        updateWidget(context, appWidgetManager, appWidgetId)
    }

    /** Layout normal ou compacto conforme a largura. No Android 12+ o launcher escolhe
     *  sozinho entre os dois a cada redimensionamento; antes disso decide-se pela
     *  largura mínima reportada nas opções do widget. */
    protected fun responsiveViews(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        regularLayout: Int,
        compactLayout: Int,
        fill: (views: RemoteViews, compact: Boolean) -> Unit,
    ): RemoteViews {
        fun build(compact: Boolean) =
            RemoteViews(context.packageName, if (compact) compactLayout else regularLayout)
                .also { fill(it, compact) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return RemoteViews(mapOf(
                SizeF(100f, 100f) to build(true),
                SizeF(COMPACT_MAX_WIDTH_DP.toFloat(), 100f) to build(false),
            ))
        }
        val minWidth = mgr.getAppWidgetOptions(widgetId)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, COMPACT_MAX_WIDTH_DP)
        return build(minWidth < COMPACT_MAX_WIDTH_DP)
    }

    protected fun pendingIntent(context: Context, action: String, requestCode: Int): PendingIntent {
        val intent = Intent(context, providerClass).apply { this.action = action }
        return PendingIntent.getBroadcast(
            context, requestCode, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    protected fun launchPendingIntent(context: Context): PendingIntent? {
        val i = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return PendingIntent.getActivity(context, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /** Resolve drawable atual para o botão repeat com base no modo. */
    protected fun repeatDrawable(repeatMode: Int): Int = when (repeatMode) {
        1 -> R.drawable.ic_widget_repeat_all
        2 -> R.drawable.ic_widget_repeat_one
        else -> R.drawable.ic_widget_repeat_off
    }

    /** Aplica o estilo de botões escolhido na app (imagens desenhadas pelo
     *  Flutter). Só no Android 12+: antes disso o RemoteViews não consegue
     *  tirar o `tint` do layout, que pintaria a imagem toda de uma cor.
     *  [hasPrev]/[hasNext]: o layout tem esses botões (um id inexistente
     *  faria o widget falhar ao carregar). */
    /** Ícone clássico de play/pausa — só quando não há estilo personalizado.
     *  Duas imagens na mesma vista faziam o launcher do MIUI deslocar todas
     *  as seguintes um botão para a direita. */
    /** Ícone clássico de play/pausa, com o círculo na cor da capa (como no
     *  A tocar). Sem capa — ou Android < 12 — fica a cor de destaque normal. */
    @Suppress("UNUSED_PARAMETER")
    protected fun setPlayPauseClassic(
        context: Context,
        views: RemoteViews,
        res: Int,
        artwork: Bitmap? = null,
    ) {
        views.setImageViewResource(R.id.widget_play_pause, res)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val accent = artwork?.let { accentFromArt(it) } ?: return
        views.setColorStateList(
            R.id.widget_play_pause,
            "setBackgroundTintList",
            android.content.res.ColorStateList.valueOf(accent),
        )
        // Ícone preto ou branco, o que tiver mais contraste com o círculo.
        val ink = if (androidx.core.graphics.ColorUtils.calculateLuminance(accent) > 0.179)
            android.graphics.Color.BLACK else android.graphics.Color.WHITE
        views.setColorStateList(
            R.id.widget_play_pause,
            "setImageTintList",
            android.content.res.ColorStateList.valueOf(ink),
        )
    }

    /** Cor viva da capa: a tonalidade com mais peso entre os píxeis
     *  saturados; capas neutras ficam num cinza escuro. */
    private fun accentFromArt(art: Bitmap): Int? = try {
        val s = 24
        val small = Bitmap.createScaledBitmap(art, s, s, true)
        val hsl = FloatArray(3)
        val weight = DoubleArray(12)
        val sumH = DoubleArray(12); val sumS = DoubleArray(12); val sumL = DoubleArray(12)
        for (y in 0 until s) for (x in 0 until s) {
            androidx.core.graphics.ColorUtils.colorToHSL(small.getPixel(x, y), hsl)
            if (hsl[1] < 0.25f || hsl[2] < 0.15f || hsl[2] > 0.85f) continue
            val b = ((hsl[0] / 30f).toInt()).coerceIn(0, 11)
            val w = hsl[1].toDouble()
            weight[b] += w; sumH[b] += hsl[0] * w; sumS[b] += hsl[1] * w; sumL[b] += hsl[2] * w
        }
        if (small !== art) small.recycle()
        val best = weight.indices.maxByOrNull { weight[it] } ?: 0
        if (weight[best] < 4.0) {
            0xFF2B2B2B.toInt() // capa sem cor forte
        } else {
            val w = weight[best]
            val out = floatArrayOf(
                (sumH[best] / w).toFloat(),
                (sumS[best] / w).toFloat().coerceIn(0.45f, 0.95f),
                (sumL[best] / w).toFloat().coerceIn(0.38f, 0.58f),
            )
            androidx.core.graphics.ColorUtils.HSLToColor(out)
        }
    } catch (_: Exception) { null }

    /** Desligado: o launcher do MIUI estragava/trocava as imagens personalizadas
     *  a cada play/next. Os widgets ficam sempre com os controlos clássicos. */
    protected fun styleControls(
        context: Context,
        views: RemoteViews,
        isPlaying: Boolean,
        hasPrev: Boolean,
        hasNext: Boolean,
    ) {
        if (!STYLED_WIDGET_CONTROLS) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val prefs = context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
        if (prefs.getInt(WidgetConstants.KEY_CONTROL_STYLE, 0) == 0) return
        fun apply(id: Int, key: String) {
            // Por URI (ver WidgetControlProvider): carregado na hora, na
            // própria vista — Bitmap/Icon trocavam-se entre botões no MIUI.
            val path = prefs.getString(key, null) ?: return
            // Bitmap novo a cada atualização (nunca partilhado nem em cache):
            // o MIUI baralhava URIs/Icons e bitmaps reutilizados.
            val bmp = try { BitmapFactory.decodeFile(path) } catch (_: Exception) { null } ?: return
            views.setImageViewBitmap(id, bmp)
            views.setInt(id, "setBackgroundResource", 0)
            views.setViewPadding(id, 0, 0, 0, 0)
            views.setColorStateList(id, "setImageTintList", null)
        }
        apply(
            R.id.widget_play_pause,
            if (isPlaying) WidgetConstants.KEY_CONTROL_PAUSE else WidgetConstants.KEY_CONTROL_PLAY,
        )
        if (hasPrev) apply(R.id.widget_prev, WidgetConstants.KEY_CONTROL_PREV)
        if (hasNext) apply(R.id.widget_next, WidgetConstants.KEY_CONTROL_NEXT)
    }

    /** Drawable para favorito conforme estado. */
    protected fun favoriteDrawable(isFavorite: Boolean): Int =
        if (isFavorite) R.drawable.ic_favorite else R.drawable.ic_favorite_border

    /** Play/próxima/anterior. Fala direto com o Dart pelo motor vivo — o
     *  `ACTION_MEDIA_BUTTON` perdia-se quando o AudioService já tinha parado
     *  (app fechado com a música em pausa). Sem motor (app limpo dos recentes)
     *  arranca a app invisível para restaurar a última música e executar a ação. */
    private fun mediaAction(context: Context, action: String, keyCode: Int) {
        val engine = liveEngine()
        if (engine == null) {
            AppEngine.startHeadless(context, action)
            return
        }
        val app = context.applicationContext
        try {
            MethodChannel(engine.dartExecutor.binaryMessenger, WidgetConstants.WIDGET_CHANNEL)
                .invokeMethod("mediaAction", action, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        if (result != true) sendMediaButton(app, keyCode)
                    }
                    override fun error(code: String, msg: String?, details: Any?) = sendMediaButton(app, keyCode)
                    override fun notImplemented() = sendMediaButton(app, keyCode)
                })
        } catch (_: Exception) {
            sendMediaButton(context, keyCode)
        }
    }

    private fun sendMediaButton(context: Context, keyCode: Int) {
        val pkg = context.packageName
        val down = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            setPackage(pkg)
            putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
        }
        val up = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            setPackage(pkg)
            putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_UP, keyCode))
        }
        context.sendBroadcast(down)
        context.sendBroadcast(up)
    }

    /** Invoca um método no Flutter via FlutterEngine cacheado.
     *  Retorna `true` se o engine estava vivo e a chamada foi enviada; `false` se o app
     *  está killed — nesse caso o caller não deve fazer optimistic update no prefs. */
    private fun invokeFlutter(context: Context, method: String): Boolean {
        val engine = liveEngine() ?: return false
        return try {
            MethodChannel(engine.dartExecutor.binaryMessenger, WidgetConstants.WIDGET_CHANNEL)
                .invokeMethod(method, null)
            true
        } catch (_: Exception) {
            false
        }
    }

    /** Motor Flutter ainda em execução. A chave do audio_service sai do cache
     *  quando ele destrói o motor; a nossa ([WidgetConstants.FLUTTER_ENGINE_ID])
     *  pode ficar a apontar para um motor já destruído. */
    private fun liveEngine(): FlutterEngine? {
        val cache = FlutterEngineCache.getInstance()
        if (!cache.contains(AudioServicePlugin.getFlutterEngineId())) return null
        return cache.get(WidgetConstants.FLUTTER_ENGINE_ID)
    }

    /** Refresha TODOS os providers de widget — necessário porque o utilizador pode
     *  ter widgets de classes diferentes (Music + Large + Capsule…) na mesma tela,
     *  e mudar fav/repeat afeta o estado global de reprodução. */
    private fun refreshAllProviders(context: Context) {
        for (cls in ALL_PROVIDERS) {
            updateAllWidgets(context, cls)
        }
    }

    private fun openApp(context: Context, route: String? = null) {
        val i = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (route != null) i.putExtra(WidgetConstants.EXTRA_DEEPLINK_ROUTE, route)
        context.startActivity(i)
    }

    private fun loadRoundedBitmap(path: String, radiusFraction: Float): Bitmap? {
        return try {
            // 1) Lê só os metadados — sem alocar pixels.
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            val srcW = bounds.outWidth
            val srcH = bounds.outHeight
            if (srcW <= 0 || srcH <= 0) return null

            // 2) Subsample para alvo ~256px (suficiente para qualquer slot de widget;
            //    evita ANR/OOM em artwork 2000×2000 que poderia ocupar ~16MB).
            val target = 256
            var sample = 1
            while ((srcW / (sample * 2)) >= target && (srcH / (sample * 2)) >= target) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val src = BitmapFactory.decodeFile(path, opts) ?: return null

            val size = minOf(src.width, src.height)
            val sq = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(sq)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = BitmapShader(src, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            }
            val r = size * radiusFraction
            val rect = RectF(0f, 0f, size.toFloat(), size.toFloat())
            if (r > 0f) canvas.drawRoundRect(rect, r, r, paint) else canvas.drawRect(rect, paint)
            if (src !== sq) src.recycle()
            sq
        } catch (_: Exception) { null }
    }

    companion object {
        /** Imagens dos botões já lidas (são poucas e pequenas). */
        /** Mantido para o AppEngine; as imagens já não ficam em memória. */
        fun clearControlCache() {}

        /** Estilos personalizados nos widgets (desligado, ver styleControls). */
        private const val STYLED_WIDGET_CONTROLS = false

        /** Abaixo desta largura (dp) os widgets 3 colunas passam ao layout compacto. */
        private const val COMPACT_MAX_WIDTH_DP = 240

        private val ALL_PROVIDERS: List<Class<*>> = listOf(
            MusicWidgetProvider::class.java,
            WidgetLargeProvider::class.java,
            WidgetMediumSearchProvider::class.java,
            WidgetCapsuleProvider::class.java,
            WidgetRecommendationProvider::class.java,
            WidgetRecommendedProvider::class.java,
        )

        fun updateAllWidgets(context: Context, providerClass: Class<*>) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, providerClass))
            if (ids.isNotEmpty()) {
                context.sendBroadcast(
                    Intent(context, providerClass).apply {
                        action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                        putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    }
                )
            }
        }
    }
}
