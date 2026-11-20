package com.constanza.constanza_player

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.widget.RemoteViews

/**
 * Widget Letra — linha anterior, linha cantada (destaque) e seguinte.
 *
 * A zona da letra é um ViewFlipper com dois blocos iguais (A/B). Quando a
 * linha muda, o bloco escondido recebe o texto novo e passa a ser o visível:
 * o ViewFlipper anima a troca (entra a subir, o anterior sai para cima). A
 * troca é feita com partiallyUpdateAppWidget para a View continuar viva —
 * um updateAppWidget completo recriava-a e a animação perdia-se.
 */
class WidgetLyricsProvider : BaseWidgetProvider() {
    override val layoutRes get() = R.layout.widget_lyrics
    override val providerClass get() = WidgetLyricsProvider::class.java
    override val artworkRadiusFraction: Float = 0.22f

    override fun bindViews(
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
    ) {
        val views = RemoteViews(context.packageName, layoutRes)
        views.setTextViewText(R.id.widget_title, "$title · $artist")
        setPlayPauseClassic(context, views, playPauseRes, artwork)
        styleControls(context, views, isPlaying, false, false)
        if (artwork != null) views.setImageViewBitmap(R.id.widget_artwork, artwork)

        // Atualização completa: os dois blocos com o texto atual, sem animar.
        val slot = slot(context)
        fillBlock(context, views, 0)
        fillBlock(context, views, 1)
        views.setDisplayedChild(R.id.widget_lyric_flipper, slot)

        views.setOnClickPendingIntent(
            R.id.widget_play_pause,
            pendingIntent(context, WidgetConstants.ACTION_PLAY_PAUSE, 70),
        )
        // Toque em qualquer outro sítio abre diretamente a tela de letras.
        views.setOnClickPendingIntent(
            R.id.widget_root,
            pendingIntent(context, WidgetConstants.ACTION_OPEN_LYRICS, 71),
        )
        mgr.updateAppWidget(widgetId, views)
    }

    companion object {
        private const val KEY_SLOT = "widget_lyric_slot"

        fun updateAllWidgets(context: Context) =
            BaseWidgetProvider.updateAllWidgets(context, WidgetLyricsProvider::class.java)

        private fun slot(context: Context) =
            context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
                .getInt(KEY_SLOT, 0)

        private fun fillBlock(context: Context, views: RemoteViews, block: Int) {
            val prefs = context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
            val prev = prefs.getString(WidgetConstants.KEY_LYRIC_PREV, "") ?: ""
            val cur = prefs.getString(WidgetConstants.KEY_LYRIC_CUR, "") ?: ""
            val next = prefs.getString(WidgetConstants.KEY_LYRIC_NEXT, "") ?: ""
            val (p, c, n) = if (block == 0) {
                Triple(R.id.widget_lyric_prev_a, R.id.widget_lyric_cur_a, R.id.widget_lyric_next_a)
            } else {
                Triple(R.id.widget_lyric_prev_b, R.id.widget_lyric_cur_b, R.id.widget_lyric_next_b)
            }
            views.setTextViewText(p, prev)
            views.setTextViewText(c, cur.ifEmpty { context.getString(R.string.widget_lyrics_empty) })
            views.setTextViewText(n, next)
        }

        /** Linha nova: escreve no bloco escondido e mostra-o com animação. */
        fun pushLine(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, WidgetLyricsProvider::class.java))
            if (ids.isEmpty()) return
            val prefs = context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
            val next = 1 - prefs.getInt(KEY_SLOT, 0)
            prefs.edit().putInt(KEY_SLOT, next).apply()
            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.widget_lyrics)
                fillBlock(context, views, next)
                views.setDisplayedChild(R.id.widget_lyric_flipper, next)
                mgr.partiallyUpdateAppWidget(id, views)
            }
        }
    }
}
