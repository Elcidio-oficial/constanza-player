import 'dart:async';

import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/pages/idle/idle_styles.dart';

export 'package:constanza_player/presentation/pages/idle/idle_styles.dart'
    show IdleStyle, idleStyleProvider, idleStyleName, IdleStyleView, IdleData;
import 'package:constanza_player/presentation/providers/artwork_provider.dart';
import 'package:constanza_player/presentation/providers/player_provider.dart';

// ============================================================
// DEFINIÇÃO — ligado/desligado nas Configurações
// ============================================================

class IdleScreenNotifier extends StateNotifier<bool> {
  IdleScreenNotifier() : super(false) {
    _load();
  }

  static const _key = 'idle_screen_enabled';

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) state = p.getBool(_key) ?? false;
  }

  Future<void> set(bool v) async {
    state = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_key, v);
  }
}

final idleScreenProvider = StateNotifierProvider<IdleScreenNotifier, bool>(
  (ref) => IdleScreenNotifier(),
);

/// Para o ecrã de repouso abrir ao desligar o celular **fora da app**, o
/// Android exige "sobrepor a outras apps" (e o MIUI/HyperOS também "janelas
/// pop-up em segundo plano" + "ecrã de bloqueio"). Pede-as ao ligar a opção.
Future<void> ensureIdleBackgroundPermissions(BuildContext context) async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  const screen = MethodChannel('com.constanza.screen');
  Map<Object?, Object?>? st;
  try {
    st = await screen.invokeMethod<Map<Object?, Object?>>(
      'idleBackgroundStatus',
    );
  } catch (_) {
    return;
  }
  if (st == null || !context.mounted) return;
  final overlay = st['overlay'] == true;
  final miui = st['miui'] == true;
  if (overlay && !miui) return;
  final l10n = AppLocalizations.of(context);
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.idleScreenTitle),
      content: Text(
        overlay ? l10n.idleBgPermMiui : l10n.idleBgPermOverlay,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(l10n.commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(l10n.idleBgPermOpen),
        ),
      ],
    ),
  );
  if (go != true) return;
  await screen
      .invokeMethod('openIdlePermissions', {'miui': overlay && miui})
      .catchError((_) {});
}

// ============================================================
// VIGIA — abre o ecrã de repouso quando a app fica parada
// ============================================================

/// Envolve a app: cada toque reinicia a contagem. Ao fim de [after] sem
/// toques, com uma música carregada e a definição ligada, abre o ecrã.
class IdleWatcher extends ConsumerStatefulWidget {
  const IdleWatcher({super.key, required this.navigator, required this.child});

  /// Navegador da app (o vigia fica acima dele, para ver todos os toques).
  final NavigatorState? Function() navigator;
  final Widget child;

  /// Tempo sem toques até abrir.
  static const after = Duration(seconds: 30);

  /// Ecrãs que já tratam do ecrã ligado (Modo Carro) bloqueiam o vigia.
  static int blockers = 0;

  @override
  ConsumerState<IdleWatcher> createState() => _IdleWatcherState();
}

class _IdleWatcherState extends ConsumerState<IdleWatcher>
    with WidgetsBindingObserver {
  Timer? _timer;

  static const _screen = MethodChannel('com.constanza.screen');
  bool? _armed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // O Android avisa quando o ecrã se apaga com a opção ligada.
    _screen.setMethodCallHandler((call) async {
      if (call.method == 'openIdle') _openNow();
    });
    _restart();
  }

  /// Arma (ou desarma) a abertura ao desligar o ecrã no Android.
  void _syncArmed(bool on) {
    if (_armed == on) return;
    _armed = on;
    _screen.invokeMethod('setIdleOnScreenOff', {'on': on}).catchError((_) {});
  }

  /// Abre já o ecrã de repouso (pedido pelo Android ao apagar o ecrã).
  void _openNow() {
    if (!mounted || IdlePlayerPage.isOpen) return;
    final nav = widget.navigator();
    if (nav == null) return;
    _timer?.cancel();
    IdlePlayerPage.open(nav).whenComplete(() {
      if (mounted) _restart();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Em segundo plano não conta: só a app aberta e parada.
    if (s == AppLifecycleState.resumed) {
      _restart();
    } else {
      _timer?.cancel();
    }
  }

  /// O ecrã de repouso só abre ao bloquear o dispositivo (ecrã apagado,
  /// ver [_openNow]); já não abre por inatividade com a app em uso.
  void _restart() {
    _timer?.cancel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Quando é ligada, a contagem começa nesse instante.
    ref.listen<bool>(idleScreenProvider, (_, on) {
      if (on) _restart();
    });
    // Só arma o "abrir ao desligar o ecrã" com a opção ligada e música.
    final armed =
        ref.watch(idleScreenProvider) &&
        ref.watch(playerProvider.select((s) => s.currentSong != null));
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncArmed(armed));
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _restart(),
      child: widget.child,
    );
  }
}

/// Dados do ecrã de repouso a partir do player e da capa atuais. Usado pela
/// página e pelas pré-visualizações nas Configurações.
IdleData idleDataOf(BuildContext context, WidgetRef ref, DateTime now) {
  final l10n = AppLocalizations.of(context);
  final p = ref.watch(playerProvider);
  final palette = ref.watch(artworkPaletteProvider);
  final raw = palette?.vibrant ?? const Color(0xFF9A9A9A);
  final hsl = HSLColor.fromColor(raw);
  final neutral = hsl.saturation < 0.12;
  return IdleData(
    song: p.currentSong,
    isPlaying: p.isPlaying,
    progress: p.progress,
    position: p.positionFormatted,
    duration: p.durationFormatted,
    next: [
      if (p.currentIndex >= 0)
        for (final s in p.queue.skip(p.currentIndex + 1).take(4)) s,
    ],
    now: now,
    locale: Localizations.localeOf(context).toLanguageTag(),
    vibrant: neutral ? const Color(0xFFD9D9D9) : raw,
    // Destaque claro e vivo, legível sobre fundos escuros.
    accent: neutral
        ? const Color(0xFFEDEDED)
        : hsl
              .withSaturation(hsl.saturation.clamp(0.55, 0.95))
              .withLightness(hsl.lightness.clamp(0.6, 0.72))
              .toColor(),
    // Chão: a cor da capa quase apagada — escuro para OLED, não preto morto.
    ground: neutral
        ? const Color(0xFF0B0B0B)
        : hsl
              .withSaturation(hsl.saturation.clamp(0.3, 0.6))
              .withLightness(0.07)
              .toColor(),
    l10n: l10n,
  );
}

/// Folha para escolher o estilo, com pré-visualização ao vivo de cada um.
Future<void> showIdleStylePicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _IdleStylePicker(),
  );
}

class _IdleStylePicker extends ConsumerStatefulWidget {
  const _IdleStylePicker();

  @override
  ConsumerState<_IdleStylePicker> createState() => _IdleStylePickerState();
}

class _IdleStylePickerState extends ConsumerState<_IdleStylePicker> {
  late final PageController _pages = PageController(
    viewportFraction: 0.62,
    initialPage: ref.read(idleStyleProvider).index,
  );
  late int _index = ref.read(idleStyleProvider).index;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final mq = MediaQuery.of(context);
    final current = ref.watch(idleStyleProvider);
    final data = idleDataOf(context, ref, DateTime.now());
    // As pré-visualizações são o ecrã real, desenhado no tamanho do telefone
    // e reduzido — o que se vê é exatamente o que vai aparecer.
    final phone = mq.size;
    final previewH = (mq.size.height * 0.5).clamp(280.0, 520.0);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.idleStyleTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          SizedBox(
            height: previewH,
            child: PageView.builder(
              controller: _pages,
              itemCount: IdleStyle.values.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) {
                final s = IdleStyle.values[i];
                final selected = s == current;
                return AnimatedScale(
                  scale: i == _index ? 1 : 0.9,
                  duration: const Duration(milliseconds: 200),
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ref.read(idleStyleProvider.notifier).set(s);
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant,
                          width: selected ? 3 : 1,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(15),
                        child: IgnorePointer(
                          child: FittedBox(
                            child: SizedBox(
                              width: phone.width,
                              height: phone.height,
                              child: MediaQuery(
                                data: mq.copyWith(
                                  padding: const EdgeInsets.only(top: 24),
                                ),
                                child: IdleStyleView(style: s, data: data),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Text(
            idleStyleName(l10n, IdleStyle.values[_index]),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FilledButton(
                  onPressed: IdleStyle.values[_index] == current
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          ref
                              .read(idleStyleProvider.notifier)
                              .set(IdleStyle.values[_index]);
                        },
                  child: Text(
                    IdleStyle.values[_index] == current
                        ? l10n.idleStyleInUse
                        : l10n.idleStyleUse,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

// ============================================================
// ECRÃ DE REPOUSO
// ============================================================

class IdlePlayerPage extends ConsumerStatefulWidget {
  const IdlePlayerPage({super.key});

  static bool isOpen = false;

  static Future<void> open(NavigatorState nav) {
    return nav.push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 600),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => const IdlePlayerPage(),
        transitionsBuilder: (_, a, __, child) =>
            FadeTransition(opacity: a, child: child),
      ),
    );
  }

  @override
  ConsumerState<IdlePlayerPage> createState() => _IdlePlayerPageState();
}

class _IdlePlayerPageState extends ConsumerState<IdlePlayerPage> {
  static const _screen = MethodChannel('com.constanza.screen');

  /// Sem toques durante isto, o brilho baixa.
  static const _dimAfter = Duration(minutes: 1);

  /// Brilho do ecrã quando escurecido (0..1).
  static const _dimLevel = 0.06;

  Timer? _dimTimer;
  Timer? _clock;
  bool _dim = false;

  /// Quanto o ecrã já foi arrastado para baixo (px).
  double _pull = 0;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    IdlePlayerPage.isOpen = true;
    // O ecrã nunca se apaga enquanto esta página estiver aberta.
    _screen.invokeMethod('keepOn').catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _wake();
    _clock = Timer.periodic(const Duration(seconds: 5), (_) {
      final n = DateTime.now();
      if (n.minute != _now.minute && mounted) setState(() => _now = n);
    });
  }

  void _wake() {
    _dimTimer?.cancel();
    if (_dim) {
      setState(() => _dim = false);
      _screen.invokeMethod('setBrightness', {'value': -1.0}).catchError((_) {});
    }
    _dimTimer = Timer(_dimAfter, () {
      if (!mounted) return;
      setState(() => _dim = true);
      _screen
          .invokeMethod('setBrightness', {'value': _dimLevel})
          .catchError((_) {});
    });
  }

  @override
  void dispose() {
    IdlePlayerPage.isOpen = false;
    _dimTimer?.cancel();
    _clock?.cancel();
    _screen.invokeMethod('setBrightness', {'value': -1.0}).catchError((_) {});
    _screen.invokeMethod('release').catchError((_) {});
    // Fechado: a app deixa de se mostrar por cima do bloqueio.
    _screen.invokeMethod('idleClosed').catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = ref.watch(idleStyleProvider);
    final mq = MediaQuery.of(context);
    final data = idleDataOf(context, ref, _now);

    final h = mq.size.height;
    return PopScope(
      child: Listener(
        // Qualquer toque só acorda o ecrã: não há controlos de reprodução
        // aqui (o ecrã não hiberna e anda no bolso).
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _wake(),
        child: GestureDetector(
          // Arrastar para baixo devolve à app.
          onVerticalDragUpdate: (d) =>
              setState(() => _pull = (_pull + d.delta.dy).clamp(0.0, h)),
          onVerticalDragEnd: (d) {
            final fast = (d.primaryVelocity ?? 0) > 700;
            if (fast || _pull > h * 0.22) {
              HapticFeedback.lightImpact();
              Navigator.of(context).maybePop();
            } else {
              setState(() => _pull = 0);
            }
          },
          child: Scaffold(
            backgroundColor: Colors.black,
            body: AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle.light,
              child: AnimatedContainer(
                duration: _pull == 0
                    ? const Duration(milliseconds: 260)
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                transform: Matrix4.translationValues(0, _pull, 0),
                child: AnimatedOpacity(
                  // Escurecido: o conteúdo também recua.
                  opacity: _dim ? 0.55 : (1 - _pull / (h * 0.6)).clamp(0.2, 1),
                  duration: const Duration(milliseconds: 700),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      IdleStyleView(style: style, data: data),
                      // Pista do gesto, igual em todos os estilos.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: mq.padding.bottom + 10,
                        child: IgnorePointer(
                          child: Column(
                            children: [
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: Color(0x66FFFFFF),
                                size: 20,
                              ),
                              Text(
                                l10n.idleSwipeHint,
                                style: const TextStyle(
                                  color: Color(0x66FFFFFF),
                                  fontSize: 11,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
