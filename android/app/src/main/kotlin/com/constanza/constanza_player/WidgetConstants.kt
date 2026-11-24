package com.constanza.constanza_player

object WidgetConstants {
    const val PREFS = "widget_prefs"
    const val KEY_TITLE = "widget_title"
    const val KEY_ARTIST = "widget_artist"
    const val KEY_IS_PLAYING = "widget_is_playing"
    const val KEY_ARTWORK_PATH = "widget_artwork_path"
    const val KEY_IS_FAVORITE = "widget_is_favorite"
    const val KEY_REPEAT_MODE = "widget_repeat_mode" // 0=off, 1=all, 2=one
    // Estilo dos botões (0 = clássico, ícones do layout) e imagens por botão.
    const val KEY_CONTROL_STYLE = "widget_control_style"
    const val KEY_CONTROL_PLAY  = "widget_control_play"
    const val KEY_CONTROL_PAUSE = "widget_control_pause"
    const val KEY_CONTROL_PREV  = "widget_control_prev"
    const val KEY_CONTROL_NEXT  = "widget_control_next"
    const val KEY_LYRIC_PREV = "widget_lyric_prev"
    const val KEY_LYRIC_CUR = "widget_lyric_cur"
    const val KEY_LYRIC_NEXT = "widget_lyric_next"

    const val ACTION_PREV          = "com.constanza.constanza_player.WIDGET_PREV"
    const val ACTION_PLAY_PAUSE    = "com.constanza.constanza_player.WIDGET_PLAY_PAUSE"
    const val ACTION_NEXT          = "com.constanza.constanza_player.WIDGET_NEXT"
    const val ACTION_OPEN_SEARCH   = "com.constanza.constanza_player.WIDGET_OPEN_SEARCH"
    const val ACTION_OPEN_QUEUE    = "com.constanza.constanza_player.WIDGET_OPEN_QUEUE"
    const val ACTION_TOGGLE_FAV    = "com.constanza.constanza_player.WIDGET_TOGGLE_FAV"
    const val ACTION_TOGGLE_REPEAT = "com.constanza.constanza_player.WIDGET_TOGGLE_REPEAT"
    const val ACTION_OPEN_PLAYLISTS    = "com.constanza.constanza_player.WIDGET_OPEN_PLAYLISTS"
    const val ACTION_OPEN_SETTINGS     = "com.constanza.constanza_player.WIDGET_OPEN_SETTINGS"
    const val ACTION_OPEN_NOW_PLAYING  = "com.constanza.constanza_player.WIDGET_OPEN_NOW_PLAYING"
    const val ACTION_OPEN_SLEEP_TIMER  = "com.constanza.constanza_player.WIDGET_OPEN_SLEEP_TIMER"
    const val ACTION_OPEN_LYRICS       = "com.constanza.constanza_player.WIDGET_OPEN_LYRICS"

    const val EXTRA_DEEPLINK_ROUTE = "deeplink_route"

    /** Play/próxima/anterior pedido num widget com o processo morto (app limpo
     *  dos recentes). O motor arranca sem ecrã ([AppEngine.startHeadless]) e o
     *  Dart executa a ação depois de restaurar a última música. */
    const val KEY_PENDING_MEDIA_ACTION = "widget_pending_media_action"

    const val FLUTTER_ENGINE_ID = "constanza_main_engine"
    const val WIDGET_CHANNEL    = "com.constanza.constanza_player/widget"

    /** Canal para abrir áudio externo (leitor padrão) e checar/abrir defaults. */
    const val INTENT_CHANNEL    = "com.constanza.constanza_player/intent"

    /** Canal do leitor flutuante (system overlay sobre o explorador). */
    const val FLOATING_CHANNEL  = "com.constanza.constanza_player/floating"

    /** Canal da letra flutuante (system overlay por cima de qualquer app). */
    const val FLOATING_LYRICS_CHANNEL = "com.constanza.constanza_player/floating_lyrics"
}
