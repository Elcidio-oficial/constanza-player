package com.constanza.constanza_player

// MainActivity DEVE estender AudioServiceFragmentActivity.
// Isso garante que o FlutterEngine partilhado seja o mesmo que o
// audio_service usa internamente (validado em AudioServicePlugin.java:315).
// Se usar FlutterActivity ou FlutterFragmentActivity simples, o plugin
// detecta um "wrong engine" e lança PlatformException ao iniciar.
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.IBinder
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

// Única `FlutterActivity` do app — agarra o FlutterEngine partilhado do
// audio_service. O alvo dos intent-filters de áudio é o trampolim nativo
// [AudioOpenActivity] (NÃO-Flutter), que empurra a música por este motor ou
// reencaminha para cá a frio. Nunca há duas FlutterActivity a disputar o motor
// (era a causa do "engine evicted" → UI congelada).
class MainActivity : AudioServiceFragmentActivity() {

    /** Rota pendente vinda de um clique em widget. Drenada pelo Dart via
     *  MethodChannel "consumePendingRoute" assim que o handler estiver pronto. */
    private var pendingRoute: String? = null

    /** Áudio(s) abertos externamente (ACTION_VIEW / SEND), aguardando o Dart.
     *  Cada item é {"uri": ..., "title": ...}. Drenado por "consumePendingOpenUris"
     *  no cold start, ou empurrado via "openUris" quando o app já está vivo. */
    private var pendingOpenUris: List<Map<String, String?>> = emptyList()

    /** `true` quando o open externo deve mostrar o leitor flutuante e mandar o
     *  app para trás (em vez de aparecer a UI). Decidido na captura do intent e
     *  consumido em [onResume]. Falso no eco do fluxo "tornar padrão". */
    private var pendingFloatingShow = false

    // Marcador da faixa de amostra: ver o companion (estático, partilhado entre
    // [MainActivity] e [AudioOpenActivity] — quem dispara o "tornar padrão" é a
    // MainActivity, mas o eco do VIEW chega à AudioOpenActivity).

    /** Consome um único [onResume] transitório (o que segue um onNewIntent que
     *  já mostrou o overlay e fez moveTaskToBack no fluxo flutuante warm). */
    private var skipNextResumeReset = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighestRefreshRate()
        // Sinaliza ao trampolim que o engine está vivo/atado (ver [AudioOpenSupport.mainAlive]).
        AudioOpenSupport.mainAlive = true
        keepAudioServiceBound(applicationContext)
        captureDeepLink(intent)
        captureOpenIntent(intent)
        maybeShowFloatingEarly()
    }

    /**
     * Arranque a frio por áudio (reencaminhado pelo trampolim [AudioOpenActivity]
     * com [AudioOpenSupport.EXTRA_RESOLVED]): pede janela TRANSPARENTE — o
     * FlutterFragmentActivity usa um `FlutterView` em TextureView, transparente,
     * por isso o explorador por baixo fica à vista enquanto o motor arranca e até
     * o [onResume] mandar a task para trás. Casa com o `AudioColdStartTheme`
     * (windowIsTranslucent). Os restantes arranques (ícone/LaunchTheme, eco do
     * "tornar padrão") ficam OPACOS — splash normal, sem regressão.
     */
    override fun getBackgroundMode(): BackgroundMode =
        if (intent?.hasExtra(AudioOpenSupport.EXTRA_RESOLVED) == true) {
            BackgroundMode.transparent
        } else {
            BackgroundMode.opaque
        }

    override fun onDestroy() {
        // Engine deixa de estar atado a uma activity: o trampolim deve reencaminhar
        // (não empurrar para um motor detached) até a MainActivity renascer.
        AudioOpenSupport.mainAlive = false
        if (screenOffRegistered) {
            try { applicationContext.unregisterReceiver(screenOffReceiver) } catch (_: Exception) {}
            screenOffRegistered = false
        }
        super.onDestroy()
    }

    // ── Ecrã de repouso ao desligar o ecrã ─────────────────────────────
    //
    // Ligado pelo Dart ("setIdleOnScreenOff") só com a opção ativa e uma
    // música carregada. Ao apagar-se o ecrã, a app passa a mostrar-se por
    // cima do bloqueio e abre o ecrã de repouso — ao voltar a ligar o ecrã
    // é isso que aparece. Fechá-lo ("idleClosed") devolve o bloqueio normal.

    private var screenChannel: MethodChannel? = null
    private var idleOnScreenOff = false
    private var screenOffRegistered = false

    private val screenOffReceiver = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != Intent.ACTION_SCREEN_OFF || !idleOnScreenOff) return
            setOverLockScreen(true)
            screenChannel?.invokeMethod("openIdle", null)
            // Traz a task para a frente (fica por baixo do bloqueio até o
            // ecrã voltar a ligar). Em segundo plano o Android só o permite
            // com a permissão de sobreposição concedida.
            try {
                startActivity(
                    Intent(applicationContext, MainActivity::class.java)
                        .addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                                Intent.FLAG_ACTIVITY_SINGLE_TOP,
                        ),
                )
            } catch (_: Exception) {}
        }
    }

    private fun setIdleOnScreenOff(on: Boolean) {
        idleOnScreenOff = on
        if (on && !screenOffRegistered) {
            applicationContext.registerReceiver(
                screenOffReceiver,
                android.content.IntentFilter(Intent.ACTION_SCREEN_OFF),
            )
            screenOffRegistered = true
        }
        if (!on) setOverLockScreen(false)
    }

    @Suppress("DEPRECATION")
    private fun setOverLockScreen(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
        } else if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureDeepLink(intent)
        captureOpenIntent(intent)
        // App já vivo (warm): mostra o overlay e manda já a app para trás AQUI,
        // antes de o frame ser apresentado em onResume — assim o explorador
        // nunca chega a ser tapado pela UI.
        if (pendingFloatingShow) {
            if (FloatingPlayerManager.show(applicationContext) && moveTaskToBack(true)) {
                pendingFloatingShow = false
                // O onResume que se segue a este onNewIntent é apenas o eco de
                // voltarmos a primeiro plano antes do moveTaskToBack — não deve
                // esconder o overlay.
                skipNextResumeReset = true
                overridePendingTransition(0, 0)
            }
        }
        // App já está vivo: despacha a rota de widget imediatamente.
        dispatchPendingRoute()
        // NÃO empurramos os áudios aqui. O push (invokeMethod fire-and-forget)
        // limpava `pendingOpenUris` mesmo quando o Dart ainda não estava pronto
        // para processá-lo — perdendo a 2ª música aberta com o app vivo. Agora
        // o Dart PUXA o pendente ao voltar ao primeiro plano (lifecycle
        // `resumed` → consumePendingOpenUris), que é o único consumidor e só
        // limpa após entregar de fato.
    }

    /** Rotas que os widgets abrem (ver BaseWidgetProvider.onReceive). */
    private val ALLOWED_ROUTES = setOf(
        "/search", "/queue", "/playlists", "/settings",
        "/now-playing", "/sleep-timer", "/lyrics",
    )

    private fun captureDeepLink(intent: Intent?) {
        val route = intent?.getStringExtra(WidgetConstants.EXTRA_DEEPLINK_ROUTE) ?: return
        intent.removeExtra(WidgetConstants.EXTRA_DEEPLINK_ROUTE)
        // A activity é exportada (launcher): qualquer app podia mandar uma rota
        // arbitrária neste extra. Só aceitamos as rotas que os widgets usam.
        if (route !in ALLOWED_ROUTES) return
        pendingRoute = route
    }

    private fun dispatchPendingRoute() {
        val route = pendingRoute ?: return
        val engine = FlutterEngineCache.getInstance().get(WidgetConstants.FLUTTER_ENGINE_ID) ?: return
        try {
            MethodChannel(engine.dartExecutor.binaryMessenger, WidgetConstants.WIDGET_CHANNEL)
                .invokeMethod("navigate", route)
            pendingRoute = null
        } catch (_: Exception) {
        }
    }

    // ===== Leitor padrão: abrir áudio externo ==========================

    /** Capta os áudios de um intent reencaminhado pelo trampolim [AudioOpenActivity]:
     *   • open real a frio → itens JÁ RESOLVIDOS (uri = caminho tocável) no extra
     *     [AudioOpenSupport.EXTRA_RESOLVED] — o trampolim resolveu com o grant que
     *     esta activity não tem;
     *   • eco do "tornar padrão" → intent original (URI do MediaStore), extraído
     *     aqui para o Dart confirmar sem tocar. */
    private fun captureOpenIntent(intent: Intent?) {
        val resolved = intent?.getStringExtra(AudioOpenSupport.EXTRA_RESOLVED)
        val items = if (resolved != null) {
            AudioOpenSupport.decodeItems(resolved)
        } else {
            AudioOpenSupport.extractAudioUris(this, intent)
        }
        if (items.isEmpty()) return
        pendingOpenUris = items

        // Open real (a frio) → mostrar o leitor flutuante (se houver permissão de
        // overlay) sem trazer a UI à frente. Suprimido só para o eco do nosso
        // próprio fluxo "tornar padrão" (a faixa de amostra), que abre a UI.
        val uris = items.mapNotNull { it["uri"] }
        pendingFloatingShow =
            !AudioOpenSupport.isSetDefaultEcho(uris) && FloatingPlayerManager.canDraw(this)
    }

    /** Mostra o leitor flutuante já na chegada do intent (antes de o Flutter
     *  pintar a Home), evitando o "flash" do app. O envio para trás acontece em
     *  [onResume], quando a activity está resumida. */
    private fun maybeShowFloatingEarly() {
        if (!pendingFloatingShow) return
        FloatingPlayerManager.show(applicationContext)
    }

    /** Verifica se o Constanza é o handler padrão para abrir arquivos de áudio. */
    private fun isDefaultAudioApp(): Boolean = try {
        val probe = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(Uri.parse("content://media/external/audio/media/1"), "audio/mpeg")
            addCategory(Intent.CATEGORY_DEFAULT)
        }
        val ri = packageManager.resolveActivity(probe, PackageManager.MATCH_DEFAULT_ONLY)
        ri?.activityInfo?.packageName == packageName
    } catch (_: Exception) {
        false
    }

    /** App que hoje abre [uriString] por padrão, se for OUTRO app (ex.: Música do
     *  MIUI). Nesse caso o Android entrega o VIEW direto a ele, sem mostrar o
     *  resolver "Apenas uma vez / Sempre" — e nenhum app pode limpar o padrão de
     *  outro por código; só o utilizador, nas definições desse app.
     *  Devolve null quando não há padrão (o resolver aparece) ou quando o
     *  padrão já é o Constanza. */
    private fun otherAudioDefault(uriString: String?): Map<String, String>? = try {
        if (uriString.isNullOrEmpty()) {
            null
        } else {
            val uri = Uri.parse(uriString)
            val type = try { contentResolver.getType(uri) } catch (_: Exception) { null }
                ?: "audio/*"
            val probe = Intent(Intent.ACTION_VIEW).apply { setDataAndType(uri, type) }
            val pkg = packageManager
                .resolveActivity(probe, PackageManager.MATCH_DEFAULT_ONLY)
                ?.activityInfo?.packageName
            // Sem padrão o resolve devolve o próprio resolver do sistema.
            val isResolver = pkg == null || pkg == "android" || pkg.endsWith(".intentresolver")
            if (isResolver || pkg == packageName) {
                null
            } else {
                val label = try {
                    packageManager.getApplicationLabel(
                        packageManager.getApplicationInfo(pkg!!, 0),
                    ).toString()
                } catch (_: Exception) { pkg!! }
                mapOf("package" to pkg!!, "label" to label)
            }
        }
    } catch (_: Exception) {
        null
    }

    /** Abre a página de informações de [pkg] (onde fica "Abrir por padrão →
     *  Limpar predefinições"). */
    private fun openAppDetails(pkg: String) {
        try {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", pkg, null))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: Exception) {
            openDefaultAppSettings()
        }
    }

    /** Dispara o resolver "Abrir com" para um áudio real, SEM createChooser —
     *  assim o sistema mostra os botões "Apenas uma vez / Sempre", deixando o
     *  usuário escolher o Constanza como padrão. É o único caminho real no
     *  Android moderno (a tela de settings só gerencia links da Web). Se não
     *  houver áudio disponível, cai no settings de "Abrir por padrão". */
    private fun openAudioChooser(uriString: String?) {
        if (uriString.isNullOrEmpty()) {
            openDefaultAppSettings()
            return
        }
        // Marca a amostra para suprimir o leitor flutuante no eco (ver
        // [AudioOpenSupport.isSetDefaultEcho]) — o Dart também a suprime para não
        // tocar/navegar. Estático e partilhado: o eco do VIEW chega ao trampolim
        // [AudioOpenActivity], instância/processo-task diferente desta.
        AudioOpenSupport.setDefaultSampleUri = uriString
        AudioOpenSupport.setDefaultAtMs = System.currentTimeMillis()
        try {
            val uri = Uri.parse(uriString)
            val type = try { contentResolver.getType(uri) } catch (_: Exception) { null }
                ?: "audio/*"
            // SEM FLAG_ACTIVITY_NEW_TASK: temos contexto de Activity, então o
            // intent fica na MESMA task. Com NEW_TASK (+ taskAffinity="") o
            // sistema cria uma 2ª instância da MainActivity ao resolver "Sempre"
            // de volta para nós — dois FlutterEngine concorrendo pelo engine
            // compartilhado do AudioService → tela preta. Na mesma task o
            // singleTop reaproveita a instância existente (onNewIntent).
            val view = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, type)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(view)
        } catch (_: Exception) {
            openDefaultAppSettings()
        }
    }

    /** Abre a tela de "Abrir por padrão" do app (ou o app-info como fallback). */
    private fun openDefaultAppSettings() {
        val pkgUri = Uri.fromParts("package", packageName, null)
        val candidates = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            candidates.add(Intent("android.settings.APP_OPEN_BY_DEFAULT_SETTINGS", pkgUri))
        }
        candidates.add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri))
        candidates.add(Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS))
        for (i in candidates) {
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                startActivity(i)
                return
            } catch (_: Exception) {
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Plugins do app + cache do engine para os widgets chegarem ao Dart.
        // Se o motor já veio de um arranque sem ecrã, os plugins repetidos são
        // ignorados pelo Flutter.
        AppEngine.configure(flutterEngine)

        val screen = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.constanza.screen")
        screenChannel = screen
        screen
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIdleOnScreenOff" -> {
                        setIdleOnScreenOff(call.argument<Boolean>("on") == true)
                        result.success(null)
                    }
                    "idleClosed" -> {
                        setOverLockScreen(false)
                        result.success(null)
                    }
                    // Fora da app, o Android só deixa trazê-la para a frente
                    // com "sobrepor a outras apps"; o MIUI/HyperOS pede ainda
                    // "mostrar janelas pop-up em segundo plano" e "mostrar no
                    // ecrã de bloqueio" (não há como ler estas duas).
                    "idleBackgroundStatus" -> {
                        result.success(
                            mapOf(
                                "overlay" to FloatingPlayerManager.canDraw(this),
                                "miui" to isMiui(),
                            ),
                        )
                    }
                    "openIdlePermissions" -> {
                        openIdlePermissions(call.argument<Boolean>("miui") == true)
                        result.success(null)
                    }
                    "keepOn" -> {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    "release" -> {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    // Brilho só desta janela (0..1); negativo volta ao do sistema.
                    "setBrightness" -> {
                        val v = (call.argument<Double>("value") ?: -1.0).toFloat()
                        val lp = window.attributes
                        lp.screenBrightness =
                            if (v < 0f) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            else v.coerceIn(0.01f, 1f)
                        window.attributes = lp
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WidgetConstants.WIDGET_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (AppEngine.handleWidgetCall(applicationContext, call, result)) return@setMethodCallHandler
                when (call.method) {
                    "consumePendingRoute" -> {
                        val r = pendingRoute
                        pendingRoute = null
                        result.success(r)
                    }
                    else -> result.notImplemented()
                }
            }

        // Canal do leitor padrão: drenar áudio aberto, checar/abrir defaults.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WidgetConstants.INTENT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingOpenUris" -> {
                        val r = pendingOpenUris
                        pendingOpenUris = emptyList()
                        result.success(r)
                    }
                    "isDefaultAudioApp" -> result.success(isDefaultAudioApp())
                    "openAudioChooser" -> {
                        openAudioChooser(call.argument<String>("uri"))
                        result.success(null)
                    }
                    "openDefaultAppSettings" -> {
                        openDefaultAppSettings()
                        result.success(null)
                    }
                    "otherAudioDefault" -> result.success(otherAudioDefault(call.argument<String>("uri")))
                    "openAppDetails" -> {
                        call.argument<String>("package")?.let { openAppDetails(it) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Canal da letra flutuante (overlay por cima de qualquer app).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WidgetConstants.FLOATING_LYRICS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(FloatingPlayerManager.canDraw(this))
                    "requestPermission" -> {
                        requestOverlayPermission()
                        result.success(null)
                    }
                    "show" -> result.success(
                        FloatingLyricsManager.show(
                            applicationContext,
                            (call.argument<Number>("opacity")?.toFloat()) ?: 0.85f,
                        )
                    )
                    "hide" -> {
                        FloatingLyricsManager.hide()
                        result.success(null)
                    }
                    "setOpacity" -> {
                        FloatingLyricsManager.setOpacity(
                            (call.argument<Number>("opacity")?.toFloat()) ?: 0.85f
                        )
                        result.success(null)
                    }
                    "update" -> {
                        FloatingLyricsManager.update(
                            call.argument<String>("cur") ?: "",
                            call.argument<String>("next") ?: "",
                            call.argument<String>("curTr"),
                            call.argument<String>("nextTr"),
                            call.argument<String>("title") ?: "",
                            call.argument<List<String>>("before") ?: emptyList(),
                            call.argument<List<String>>("after") ?: emptyList(),
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Canal do leitor flutuante (system overlay sobre o explorador).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WidgetConstants.FLOATING_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasOverlayPermission" -> result.success(FloatingPlayerManager.canDraw(this))
                    "requestOverlayPermission" -> {
                        requestOverlayPermission()
                        result.success(null)
                    }
                    "showFloatingPlayer" -> {
                        val shown = FloatingPlayerManager.show(applicationContext)
                        // Mostrado: volta o usuário ao explorador (app sai de frente).
                        if (shown) moveTaskToBack(true)
                        result.success(shown)
                    }
                    "hideFloatingPlayer" -> {
                        FloatingPlayerManager.hide()
                        result.success(null)
                    }
                    "updateFloatingProgress" -> {
                        FloatingPlayerManager.updateProgress(
                            applicationContext,
                            (call.argument<Number>("positionMs")?.toLong()) ?: 0L,
                            (call.argument<Number>("durationMs")?.toLong()) ?: 0L,
                            call.argument<Boolean>("isPlaying") ?: false,
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Pede o modo de tela com a maior taxa (ex.: 120 Hz) na resolução atual.
     *  Sem isto vários sistemas (HyperOS incluído) deixam o app a 60 Hz. O
     *  Flutter só desenha quando algo muda, então o custo extra de bateria
     *  fica restrito a rolagens e animações. */
    private fun requestHighestRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            @Suppress("DEPRECATION")
            val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display
                else windowManager.defaultDisplay
            display ?: return
            val current = display.mode
            val best = display.supportedModes
                .filter {
                    it.physicalWidth == current.physicalWidth &&
                        it.physicalHeight == current.physicalHeight
                }
                .maxByOrNull { it.refreshRate } ?: return
            if (best.modeId == current.modeId) return
            window.attributes = window.attributes.apply {
                preferredDisplayModeId = best.modeId
            }
        } catch (_: Exception) {
        }
    }

    /** Abre as Configurações para o usuário conceder "sobrepor a outras apps". */
    private fun requestOverlayPermission() {
        try {
            val i = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.fromParts("package", packageName, null),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(i)
        } catch (_: Exception) {
        }
    }

    private fun isMiui(): Boolean = try {
        @Suppress("PrivateApi")
        val sp = Class.forName("android.os.SystemProperties")
        val get = sp.getMethod("get", String::class.java)
        (get.invoke(null, "ro.miui.ui.version.name") as? String).orEmpty().isNotEmpty() ||
            (get.invoke(null, "ro.mi.os.version.name") as? String).orEmpty().isNotEmpty()
    } catch (_: Exception) {
        false
    }

    /** Overlay em falta → esse ecrã; senão, no MIUI, "Outras permissões". */
    private fun openIdlePermissions(miuiStep: Boolean) {
        if (!miuiStep) {
            requestOverlayPermission()
            return
        }
        val tries = listOf(
            Intent("miui.intent.action.APP_PERM_EDITOR")
                .setClassName(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.permissions.PermissionsEditorActivity",
                )
                .putExtra("extra_pkgname", packageName),
            Intent("miui.intent.action.APP_PERM_EDITOR")
                .putExtra("extra_pkgname", packageName),
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            ),
        )
        for (i in tries) {
            try {
                startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (_: Exception) {
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // Eco transitório após o onNewIntent warm já ter tratado tudo: não mexer.
        if (skipNextResumeReset) {
            skipNextResumeReset = false
            return
        }
        // Open externo com permissão de overlay: garante o leitor flutuante e
        // manda o app para trás (volta ao explorador) SEM mostrar a UI. O Dart
        // inicia o playback ao drenar os áudios pendentes neste mesmo ciclo.
        if (pendingFloatingShow) {
            pendingFloatingShow = false
            if (FloatingPlayerManager.show(applicationContext)) {
                moveTaskToBack(true)
                overridePendingTransition(0, 0)
                return
            }
        }
        onForegroundResume()
    }

    /** Resume "normal": a app está mesmo em primeiro plano, por isso esconde o
     *  overlay para não se sobrepor à própria UI. */
    private fun onForegroundResume() {
        FloatingPlayerManager.hide()
    }

    companion object {
        private var audioServiceConnection: ServiceConnection? = null

        /** Mantém o AudioService ligado enquanto o processo viver. Sem isto, ao
         *  sair do app com a música em pausa o audio_service desliga-se do
         *  serviço, este é destruído e leva o motor Flutter consigo — os botões
         *  dos widgets e do leitor flutuante deixavam de fazer efeito até o app
         *  voltar a ser aberto. */
        private fun keepAudioServiceBound(context: Context) {
            if (audioServiceConnection != null) return
            val conn = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName?, service: IBinder?) {}
                override fun onServiceDisconnected(name: ComponentName?) {}
            }
            val intent = Intent("android.media.browse.MediaBrowserService")
                .setComponent(ComponentName(context, AudioService::class.java))
            try {
                if (context.bindService(intent, conn, Context.BIND_AUTO_CREATE)) {
                    audioServiceConnection = conn
                }
            } catch (_: Exception) {
            }
        }
    }

    // Nota: NÃO removemos a chave WidgetConstants.FLUTTER_ENGINE_ID no onDestroy.
    // O engine é partilhado e persistente (gerido pelo audio_service, sobrevive à
    // activity). Removê-la no destroy partiria o overlay/widgets (que invocam o
    // Dart por esta chave) enquanto a música ainda toca.
}
