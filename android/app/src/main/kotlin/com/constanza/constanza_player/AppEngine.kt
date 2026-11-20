package com.constanza.constanza_player

import android.content.Context
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Configuração do motor Flutter partilhado com o audio_service, comum à
 * [MainActivity] e ao arranque SEM ecrã pelos widgets.
 *
 * App limpo dos recentes + play no widget: em vez de abrir uma activity (o
 * sistema desenhava sempre o splash/app por cima do ecrã inicial), o motor
 * arranca em segundo plano, o Dart restaura a última música e executa a ação
 * guardada em [WidgetConstants.KEY_PENDING_MEDIA_ACTION].
 */
object AppEngine {

    /** Plugins do próprio app + chave usada pelos widgets/overlay para chegar ao Dart. */
    fun configure(engine: FlutterEngine) {
        engine.plugins.add(AudioEffectsPlugin())
        engine.plugins.add(MediaNotificationPlugin())
        engine.plugins.add(MediaTagPlugin())
        engine.plugins.add(AudioAnalysisPlugin())
        FlutterEngineCache.getInstance().put(WidgetConstants.FLUTTER_ENGINE_ID, engine)
    }

    /** Arranca o motor sem activity e deixa [action] pendente para o Dart. */
    fun startHeadless(context: Context, action: String) {
        val app = context.applicationContext
        app.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE).edit()
            .putString(WidgetConstants.KEY_PENDING_MEDIA_ACTION, action)
            .apply()
        if (FlutterEngineCache.getInstance().contains(AudioServicePlugin.getFlutterEngineId())) return
        // Corre o main() do Dart; o canal é registado antes de o Dart o usar
        // porque as mensagens só são processadas depois de voltarmos ao looper.
        val engine = AudioServicePlugin.getFlutterEngine(app)
        configure(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, WidgetConstants.WIDGET_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (!handleWidgetCall(app, call, result)) result.notImplemented()
            }
    }

    /** Métodos do canal dos widgets que não dependem da activity.
     *  Devolve `false` se [call] não for um deles. */
    fun handleWidgetCall(context: Context, call: MethodCall, result: MethodChannel.Result): Boolean {
        val prefs = context.getSharedPreferences(WidgetConstants.PREFS, Context.MODE_PRIVATE)
        when (call.method) {
            "updateLyricWidget" -> {
                // Só a letra mudou: atualiza apenas o widget Letra.
                prefs.edit().apply {
                    putString(WidgetConstants.KEY_LYRIC_PREV, call.argument("prev") ?: "")
                    putString(WidgetConstants.KEY_LYRIC_CUR, call.argument("cur") ?: "")
                    putString(WidgetConstants.KEY_LYRIC_NEXT, call.argument("next") ?: "")
                    apply()
                }
                // Troca animada (ViewFlipper) em vez de redesenhar tudo.
                WidgetLyricsProvider.pushLine(context)
                result.success(null)
            }
            "updateWidget" -> {
                prefs.edit().apply {
                    putString(WidgetConstants.KEY_TITLE,        call.argument("title"))
                    putString(WidgetConstants.KEY_ARTIST,       call.argument("artist"))
                    putBoolean(WidgetConstants.KEY_IS_PLAYING,  call.argument("isPlaying") ?: false)
                    putBoolean(WidgetConstants.KEY_IS_FAVORITE, call.argument("isFavorite") ?: false)
                    putInt(WidgetConstants.KEY_REPEAT_MODE,     call.argument("repeatMode") ?: 0)
                    call.argument<String>("artworkPath")?.let { putString(WidgetConstants.KEY_ARTWORK_PATH, it) }
                    apply()
                }
                MusicWidgetProvider.updateAllWidgets(context)
                WidgetLargeProvider.updateAllWidgets(context)
                WidgetMediumSearchProvider.updateAllWidgets(context)
                WidgetCapsuleProvider.updateAllWidgets(context)
                WidgetRecommendationProvider.updateAllWidgets(context)
                WidgetRecommendedProvider.updateAllWidgets(context)
                WidgetLyricsProvider.updateAllWidgets(context)
                // Mesma fonte de dados alimenta o leitor flutuante.
                FloatingPlayerManager.refresh(context)
                result.success(null)
            }
            "setControlStyle" -> {
                // Estilo dos botões escolhido na app + imagens já desenhadas
                // pelo Flutter (uma por botão). Ficam em ficheiro: os widgets
                // usam-nas mesmo com a app fechada.
                prefs.edit().apply {
                    putInt(WidgetConstants.KEY_CONTROL_STYLE, call.argument("style") ?: 0)
                    putString(WidgetConstants.KEY_CONTROL_PLAY,  call.argument("play"))
                    putString(WidgetConstants.KEY_CONTROL_PAUSE, call.argument("pause"))
                    putString(WidgetConstants.KEY_CONTROL_PREV,  call.argument("prev"))
                    putString(WidgetConstants.KEY_CONTROL_NEXT,  call.argument("next"))
                    apply()
                }
                BaseWidgetProvider.clearControlCache()
                MusicWidgetProvider.updateAllWidgets(context)
                WidgetLargeProvider.updateAllWidgets(context)
                WidgetMediumSearchProvider.updateAllWidgets(context)
                WidgetCapsuleProvider.updateAllWidgets(context)
                WidgetRecommendationProvider.updateAllWidgets(context)
                WidgetRecommendedProvider.updateAllWidgets(context)
                WidgetLyricsProvider.updateAllWidgets(context)
                result.success(null)
            }
            "consumePendingMediaAction" -> {
                val a = prefs.getString(WidgetConstants.KEY_PENDING_MEDIA_ACTION, null)
                prefs.edit().remove(WidgetConstants.KEY_PENDING_MEDIA_ACTION).apply()
                result.success(a)
            }
            else -> return false
        }
        return true
    }
}
