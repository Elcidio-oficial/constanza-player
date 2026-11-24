import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:constanza_player/presentation/widgets/tutorial/tutorial_content.dart';
import 'package:constanza_player/services/settings_storage_service.dart';

export 'package:constanza_player/presentation/widgets/tutorial/tutorial_content.dart'
    show TutorialModule, TutorialAnchors, tutorialModuleInfo;

/// Altura reservada ao cartão fixo em baixo nos passos de lista livre.
const double _kListCardReserve = 240;

/// Um passo do tutorial.
///
/// Com [anchor], o elemento marcado por um [TutorialAnchor] com esse id fica
/// destacado. Com [action], o passo só avança quando o utilizador toca nesse
/// elemento — o toque chega ao botão real, por isso o tutorial acompanha a
/// navegação de ecrã em ecrã.
@immutable
class TutorialStep {
  const TutorialStep({
    required this.icon,
    required this.title,
    required this.body,
    this.anchor,
    this.action = false,
    this.exit = TourExit.none,
    this.button,
    this.free = false,
    this.extendDown = false,
    this.optional = false,
    this.group,
    this.patience,
    this.ready,
  });
  final IconData icon;
  final String title;
  final String body;
  final String? anchor;
  final bool action;

  /// A zona destacada pode ser usada à vontade (vários toques, scroll);
  /// avança-se com o botão do cartão.
  final bool free;

  /// O destaque vai do topo do alvo até ao fundo do ecrã (listas).
  final bool extendDown;

  /// Se o alvo não aparecer, o passo — e os do mesmo [group] — é saltado
  /// sem aviso (ex.: a escolha de pastas só existe na primeira vez).
  final bool optional;
  final String? group;

  /// Quanto esperar pelo alvo antes de oferecer "Continuar" (ou de saltar
  /// um passo [optional]).
  final Duration? patience;

  /// Com isto, o botão do cartão só fica ativo quando o valor é true.
  final ValueListenable<bool>? ready;

  /// Navegação feita pelo próprio tutorial ao carregar no botão do cartão
  /// (só em passos sem [action]).
  final TourExit exit;

  /// Texto do botão principal; por omissão "Próximo"/"Concluir".
  final String? button;
}

/// O que o botão do cartão faz antes de avançar.
enum TourExit {
  none,

  /// Fecha o ecrã de cima (como o botão Voltar).
  back,

  /// Volta ao Início, fechando tudo o que estiver aberto.
  home,
}

/// Sinais que os ecrãs dão ao tutorial.
abstract final class TutorialSignals {
  /// Há pelo menos uma pasta marcada no ecrã de pastas.
  static final foldersSelected = ValueNotifier<bool>(false);

  /// Estado da biblioteca visto pelo percurso inicial: null enquanto
  /// carrega; true se ainda faltam as pastas; false se já há pastas.
  static final needsFolders = ValueNotifier<bool?>(null);
}

// ============================================================
// ESTADO — que tutoriais já foram vistos
// ============================================================

abstract final class TutorialProgress {
  static const storageKey = 'constanza_tutorials_seen';

  static Set<String> _seen() {
    if (!SettingsStorageService.isInitialized) return {};
    return {...?SettingsStorageService.safePrefs.getStringList(storageKey)};
  }

  static bool isSeen(TutorialModule m) => _seen().contains(m.name);

  static Future<void> markSeen(TutorialModule m) => markAllSeen([m]);

  static Future<void> markAllSeen(Iterable<TutorialModule> ms) async {
    if (!SettingsStorageService.isInitialized) return;
    final s = _seen()..addAll(ms.map((m) => m.name));
    await SettingsStorageService.safePrefs.setStringList(storageKey, [...s]);
  }

  static Future<void> unmark(TutorialModule m) async {
    if (!SettingsStorageService.isInitialized) return;
    final s = _seen()..remove(m.name);
    await SettingsStorageService.safePrefs.setStringList(storageKey, [...s]);
  }

  static const pendingKey = 'constanza_first_run_pending';
  static bool _pendingMemory = false;

  /// Ligado no fim do onboarding e só desligado quando o percurso
  /// "Primeiros passos" termina — se a app fechar a meio, recomeça.
  /// Enquanto estiver ligado, os tutoriais das secções não aparecem.
  static bool get firstRunPending => SettingsStorageService.isInitialized
      ? SettingsStorageService.safePrefs.getBool(pendingKey) ?? false
      : _pendingMemory;

  static Future<void> setFirstRunPending(bool value) async {
    _pendingMemory = value;
    if (!SettingsStorageService.isInitialized) return;
    await SettingsStorageService.safePrefs.setBool(pendingKey, value);
  }

  /// Biblioteca carregada e com músicas (atualizado pelo AppShell).
  ///
  /// Os "Primeiros passos" só começam com isto ligado: logo a seguir ao
  /// onboarding o Início pede para escolher as pastas de música, e o
  /// percurso não pode tapar esse ecrã nem mandar tocar em músicas que
  /// ainda não existem.
  static final libraryReady = ValueNotifier<bool>(false);

  /// Pedido para rever um módulo cujo ecrã já pode estar montado (abas).
  static final replayRequest = ValueNotifier<TutorialModule?>(null);

  static void requestReplay(TutorialModule m) {
    replayRequest.value = null;
    replayRequest.value = m;
  }

  /// Volta a mostrar todos os tutoriais ao abrir cada módulo.
  static Future<void> resetAll() async {
    if (!SettingsStorageService.isInitialized) return;
    await SettingsStorageService.safePrefs.remove(storageKey);
  }

  static int seenCount() => _seen()
      .where((n) => TutorialModule.values.any((m) => m.name == n))
      .length;
}

// ============================================================
// ÂNCORAS — marcam o elemento a destacar num passo
// ============================================================

class TutorialAnchor extends StatefulWidget {
  const TutorialAnchor({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  static final Map<String, GlobalKey> _keys = {};

  static BuildContext? _visibleContext(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    // Em abas escondidas (IndexedStack) o elemento existe mas não se vê.
    if (!TickerMode.valuesOf(ctx).enabled) return null;
    // Numa rota tapada por outra (ecrã empurrado por cima) também não.
    if (!_routeOnTop(ctx)) return null;
    return ctx;
  }

  /// A rota da âncora está no topo de todos os navegadores acima dela?
  static bool _routeOnTop(BuildContext ctx) {
    var c = ctx;
    for (var depth = 0; depth < 6; depth++) {
      final route = ModalRoute.of(c);
      if (route == null) return true;
      if (!route.isCurrent) return false;
      final nav = Navigator.maybeOf(c);
      if (nav == null) return true;
      c = nav.context;
    }
    return true;
  }

  /// Retângulo (em coordenadas globais) do elemento visível com este id.
  static Rect? rectOf(String id) {
    final ctx = _visibleContext(id);
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Faz scroll até o elemento ficar à vista.
  static void reveal(String id) {
    final ctx = _visibleContext(id);
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.35,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  State<TutorialAnchor> createState() => _TutorialAnchorState();
}

class _TutorialAnchorState extends State<TutorialAnchor> {
  final _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    TutorialAnchor._keys[widget.id] = _key;
  }

  @override
  void didUpdateWidget(TutorialAnchor old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      if (TutorialAnchor._keys[old.id] == _key) {
        TutorialAnchor._keys.remove(old.id);
      }
      TutorialAnchor._keys[widget.id] = _key;
    }
  }

  @override
  void dispose() {
    if (TutorialAnchor._keys[widget.id] == _key) {
      TutorialAnchor._keys.remove(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _key, child: widget.child);
}

// ============================================================
// GATILHO — mostra o tutorial do módulo na primeira visita
// ============================================================

class TutorialTrigger extends StatefulWidget {
  const TutorialTrigger({super.key, required this.module, required this.child});
  final TutorialModule module;
  final Widget child;

  @override
  State<TutorialTrigger> createState() => _TutorialTriggerState();
}

class _TutorialTriggerState extends State<TutorialTrigger> {
  Timer? _timer;
  int _waits = 0;

  bool get _isHome => widget.module == TutorialModule.home;

  @override
  void initState() {
    super.initState();
    TutorialProgress.replayRequest.addListener(_onReplay);
    if (_isHome && TutorialProgress.firstRunPending) {
      // Logo a seguir ao onboarding: o percurso começa pela escolha das
      // pastas, por isso não espera pela biblioteca.
      _schedule(TutorialModule.firstRun, 700);
      return;
    }
    if (TutorialProgress.isSeen(widget.module)) return;
    // Espera a transição de página e o primeiro carregamento assentarem.
    _schedule(widget.module, 900);
  }

  void _schedule(TutorialModule m, int ms) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: ms), () => _maybeShow(m));
  }

  void _onReplay() {
    final req = TutorialProgress.replayRequest.value;
    if (req == null) return;
    final mine =
        req == widget.module || (req == TutorialModule.firstRun && _isHome);
    if (mine) _schedule(req, 600);
  }

  bool _isOnTop() {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return false;
    return TutorialAnchor._routeOnTop(context);
  }

  void _maybeShow(TutorialModule m) {
    if (tutorialRunning) return;
    final first = m == TutorialModule.firstRun;
    if (!first) {
      // Os tutoriais das secções esperam pelo fim dos "Primeiros passos".
      if (TutorialProgress.firstRunPending) return;
      if (TutorialProgress.isSeen(m)) return;
    }
    // Biblioteca ainda a carregar: ainda não se sabe se faltam as pastas.
    if (first &&
        TutorialProgress.firstRunPending &&
        TutorialSignals.needsFolders.value == null &&
        _waits++ < 40) {
      _schedule(m, 300);
      return;
    }
    if (!_isOnTop()) {
      // O percurso obrigatório não pode perder-se: tenta outra vez.
      if (first && TutorialProgress.firstRunPending) _schedule(m, 700);
      return;
    }
    showTutorial(
      context,
      m,
      mandatory: first && TutorialProgress.firstRunPending,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    TutorialProgress.replayRequest.removeListener(_onReplay);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

OverlayEntry? _activeEntry;

bool get tutorialRunning => _activeEntry != null;

/// Mostra o tutorial de [module] e marca-o como visto no fim.
///
/// Vive numa camada do Overlay raiz, por cima de todas as rotas, e não numa
/// rota própria: assim os toques nos alvos navegam a app por baixo e o
/// tutorial continua no ecrã seguinte.
///
/// Com [mandatory] não há "Sair": o resto da app (incluindo o botão Voltar)
/// fica bloqueado até ao último passo.
Future<void> showTutorial(
  BuildContext context,
  TutorialModule module, {
  bool mandatory = false,
}) {
  var steps = tutorialSteps(context, module);
  // Os passos das pastas só fazem sentido se ainda não houver pastas.
  if (module == TutorialModule.firstRun &&
      TutorialSignals.needsFolders.value == false) {
    steps = [
      for (final s in steps)
        if (s.group != 'folders') s,
    ];
  }
  return showTutorialSteps(
    context,
    steps,
    mandatory: mandatory,
    onDone: () async {
      await TutorialProgress.markAllSeen([module, ...coveredBy(module)]);
      if (module == TutorialModule.firstRun) {
        await TutorialProgress.setFirstRunPending(false);
      }
    },
  );
}

/// Mostra uma sequência de passos qualquer (usado pelos módulos e testes).
Future<void> showTutorialSteps(
  BuildContext context,
  List<TutorialStep> steps, {
  VoidCallback? onDone,
  bool mandatory = false,
  Duration fallbackAfter = const Duration(seconds: 5),
}) {
  if (_activeEntry != null || steps.isEmpty) return Future.value();
  final rootNav = Navigator.of(context, rootNavigator: true);
  final overlay = rootNav.overlay;
  if (overlay == null) return Future.value();
  final router = GoRouter.maybeOf(context);
  final done = Completer<void>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _TourLayer(
      steps: steps,
      mandatory: mandatory,
      fallbackAfter: fallbackAfter,
      navigator: rootNav,
      router: router,
      onFinish: () {
        entry.remove();
        _activeEntry = null;
        onDone?.call();
        if (!done.isCompleted) done.complete();
      },
    ),
  );
  _activeEntry = entry;
  overlay.insert(entry);
  return done.future;
}

// ============================================================
// CAMADA — escurece, recorta o alvo, deixa tocar nele, mostra o cartão
// ============================================================

class _TourLayer extends StatefulWidget {
  const _TourLayer({
    required this.steps,
    required this.onFinish,
    required this.mandatory,
    required this.fallbackAfter,
    required this.navigator,
    required this.router,
  });
  final List<TutorialStep> steps;
  final VoidCallback onFinish;
  final bool mandatory;
  final Duration fallbackAfter;
  final NavigatorState navigator;
  final GoRouter? router;

  @override
  State<_TourLayer> createState() => _TourLayerState();
}

class _TourLayerState extends State<_TourLayer>
    with SingleTickerProviderStateMixin {
  int _i = 0;
  Rect? _target;
  Timer? _poll;
  bool _busy = false;

  /// Navegadores dos ecrãs por onde o percurso passou (ver _locate).
  final List<NavigatorState> _visitedNavs = [];

  /// O alvo deste passo não apareceu a tempo (sem músicas, sem álbuns…):
  /// o cartão passa a oferecer "Continuar" para nunca ficar preso.
  bool _stuck = false;
  int _ticks = 0;
  bool _revealed = false;

  static const _tick = Duration(milliseconds: 150);
  static final _always = ValueNotifier<bool>(true);

  Offset? _downAt;
  Duration? _downTime;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  TutorialStep get _step => widget.steps[_i];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
    // O alvo pode aparecer depois (outro ecrã) ou mexer-se (scroll,
    // animação): acompanha-o.
    _poll = Timer.periodic(_tick, (_) {
      _ticks++;
      _locate();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _locate() {
    if (!mounted) return;
    final anchor = _step.anchor;
    Rect? rect = anchor == null ? null : TutorialAnchor.rectOf(anchor);
    // Guarda o navegador de cada ecrã visitado: as abas (Configurações,
    // Biblioteca…) têm pilhas próprias que o "voltar ao Início" tem de limpar.
    if (rect != null) {
      final ctx = TutorialAnchor._visibleContext(anchor!);
      final nav = ctx == null ? null : Navigator.maybeOf(ctx);
      if (nav != null && !_visitedNavs.contains(nav)) _visitedNavs.add(nav);
    }
    final media = MediaQuery.of(context);
    final screen = Offset.zero & media.size;
    if (rect != null) {
      // Fora do ecrã ou meio escondido: faz scroll até ele (uma vez).
      final safe = Rect.fromLTRB(
        0,
        media.padding.top,
        screen.width,
        screen.height - media.padding.bottom,
      );
      final inside =
          safe.contains(rect.topLeft) && safe.contains(rect.bottomRight);
      if (!inside && !_revealed) {
        _revealed = true;
        TutorialAnchor.reveal(anchor!);
      }
      rect = screen.overlaps(rect) ? rect.intersect(screen).inflate(6) : null;
    }
    if (rect != null) rect = rect.intersect(screen);
    if (_step.extendDown) {
      if (rect != null) {
        // Zona livre de lista: do topo da lista até acima do cartão, que
        // fica fixo em baixo. Com scroll o primeiro item sai do ecrã, mas a
        // zona mantém-se — dá para marcar quantas pastas quiser.
        // O topo fica onde a lista começou: não sobe para a barra (Aplicar).
        final top = _target?.top ?? rect.top;
        rect = Rect.fromLTRB(
          0,
          top,
          screen.width,
          screen.height - media.padding.bottom - _kListCardReserve,
        );
      } else if (_target != null) {
        rect = _target;
      }
    }
    final patience =
        _step.patience ??
        (_step.optional ? const Duration(seconds: 3) : widget.fallbackAfter);
    final late = anchor != null && rect == null && _tick * _ticks >= patience;
    if (late && _step.optional) {
      _skipGroup();
      return;
    }
    final stuck = late;
    if (rect != _target || stuck != _stuck) {
      setState(() {
        _target = rect;
        _stuck = stuck;
      });
    }
  }

  /// Passo opcional sem alvo: salta-o e aos seguintes do mesmo grupo.
  void _skipGroup() {
    final group = _step.group;
    var n = 1;
    while (group != null &&
        _i + n < widget.steps.length &&
        widget.steps[_i + n].group == group) {
      n++;
    }
    _go(n, haptic: false);
  }

  void _go(int delta, {bool haptic = true}) {
    final next = _i + delta;
    if (next < 0) return;
    if (haptic) HapticFeedback.selectionClick();
    if (next >= widget.steps.length) {
      widget.onFinish();
      return;
    }
    setState(() {
      _i = next;
      _target = null;
      _stuck = false;
      _revealed = false;
      _ticks = 0;
    });
    _locate();
  }

  /// Botão principal do cartão: faz a navegação do passo e avança.
  Future<void> _primary() async {
    if (_busy) return;
    _busy = true;
    switch (_step.exit) {
      case TourExit.none:
        break;
      case TourExit.back:
        if (widget.navigator.canPop()) widget.navigator.pop();
      case TourExit.home:
        // Fecha os ecrãs abertos dentro das abas (ex.: Pastas dentro de
        // Configurações) — senão ao voltar à aba ainda lá estavam.
        for (final nav in _visitedNavs.reversed) {
          if (nav.mounted && nav != widget.navigator) {
            nav.popUntil((r) => r.isFirst);
          }
        }
        _visitedNavs.clear();
        widget.navigator.popUntil((r) => r.isFirst);
        widget.router?.go('/home');
    }
    if (_step.exit != TourExit.none) {
      await Future<void>.delayed(const Duration(milliseconds: 420));
    }
    _busy = false;
    if (mounted) _go(1);
  }

  /// Toque (e não arrasto) no alvo de um passo de ação: a app reage ao
  /// toque por baixo e o tutorial avança.
  void _onTargetUp(PointerUpEvent e) {
    final down = _downAt;
    final at = _downTime;
    _downAt = null;
    if (!_step.action || _busy || down == null || at == null) return;
    final moved = (e.position - down).distance;
    final held = e.timeStamp - at;
    if (moved > 18 || held > const Duration(milliseconds: 650)) return;
    _busy = true;
    Future<void>.delayed(const Duration(milliseconds: 380), () {
      _busy = false;
      if (mounted) _go(1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final step = _step;
    final target = _target;
    // Alvo que recebe toques: passo de ação ou zona livre.
    final tapTarget = (step.action || step.free) && target != null;

    Widget layer = Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          IgnorePointer(
            child: CustomPaint(
              size: size,
              painter: _DimPainter(
                hole: target,
                color: Colors.black.withValues(alpha: 0.7),
              ),
            ),
          ),
          if (!tapTarget)
            // Sem alvo para tocar: o ecrã fica parado, só o cartão responde.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
              ),
            )
          else ...[
            // Bloqueia tudo menos o alvo.
            ..._blockers(target, size),
            Positioned.fromRect(
              rect: target,
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (e) {
                  _downAt = e.position;
                  _downTime = e.timeStamp;
                },
                onPointerUp: _onTargetUp,
              ),
            ),
            if (!step.free) _Pulse(rect: target, animation: _pulse),
          ],
          _placeCard(context, target, size, media.padding),
          if (_asking) _skipPrompt(context),
        ],
      ),
    );

    // O botão Voltar do Android também fica preso: num percurso obrigatório
    // não faz nada; nos outros fecha o tutorial.
    // (Só existe com um Router por cima — a app usa go_router.)
    if (Router.maybeOf(context)?.backButtonDispatcher != null) {
      layer = BackButtonListener(
        onBackButtonPressed: () async {
          if (!widget.mandatory) widget.onFinish();
          return true;
        },
        child: layer,
      );
    }
    return layer;
  }

  List<Widget> _blockers(Rect t, Size s) {
    Widget block(Rect r) => Positioned.fromRect(
      rect: r,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: HapticFeedback.lightImpact,
      ),
    );
    return [
      block(Rect.fromLTRB(0, 0, s.width, t.top)),
      block(Rect.fromLTRB(0, t.bottom, s.width, s.height)),
      block(Rect.fromLTRB(0, t.top, t.left, t.bottom)),
      block(Rect.fromLTRB(t.right, t.top, s.width, t.bottom)),
    ];
  }

  /// Põe o cartão onde não tapa o alvo: do lado com mais espaço livre.
  /// Sem alvo, alterna entre cima e baixo para não esconder sempre a
  /// mesma zona do ecrã.
  Widget _placeCard(
    BuildContext context,
    Rect? target,
    Size size,
    EdgeInsets pad,
  ) {
    final card = _card(context);
    const margin = 16.0;
    if (target == null) {
      final top = _i.isEven;
      return Positioned(
        left: margin,
        right: margin,
        top: top ? pad.top + 72 : null,
        bottom: top ? null : pad.bottom + 150,
        child: card,
      );
    }
    if (_step.extendDown) {
      return Positioned(
        left: margin,
        right: margin,
        bottom: pad.bottom + 12,
        child: card,
      );
    }
    final spaceAbove = target.top - pad.top;
    final spaceBelow = size.height - target.bottom - pad.bottom;
    return spaceBelow >= spaceAbove
        ? Positioned(
            left: margin,
            right: margin,
            top: target.bottom + 20,
            child: card,
          )
        : Positioned(
            left: margin,
            right: margin,
            bottom: size.height - target.top + 20,
            child: card,
          );
  }

  bool _asking = false;

  /// "Saltar tutorial": pede confirmação num cartão por cima do percurso.
  /// (Um diálogo normal ficaria por baixo da camada do tutorial.)
  void _confirmSkip(BuildContext context) {
    HapticFeedback.selectionClick();
    setState(() => _asking = true);
  }

  Widget _skipPrompt(BuildContext context) {
    final theme = Theme.of(context);
    final strings = tutorialUiStrings(context);
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Material(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 16, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.skipTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 10),
                      Text(strings.skipBody),
                      const SizedBox(height: 8),
                      OverflowBar(
                        alignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => setState(() => _asking = false),
                            child: Text(strings.cancel),
                          ),
                          FilledButton(
                            onPressed: widget.onFinish,
                            child: Text(strings.skipConfirm),
                          ),
                        ],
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

  Widget _card(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = tutorialUiStrings(context);
    final step = _step;
    final n = widget.steps.length;
    final last = _i == n - 1;
    // Passo que só avança com um toque no alvo (ou à espera dele).
    // Zona livre ainda sem alvo (ex.: pastas a carregar) espera como os
    // passos de ação.
    final waitsForTap = step.action || (step.free && _target == null);
    final showContinue = waitsForTap && _stuck;

    final buttons = <Widget>[
      // Saltar existe sempre (também nos "Primeiros passos"), com
      // confirmação para não sair por engano.
      if (!last)
        TextButton(
          onPressed: () => _confirmSkip(context),
          child: Text(strings.skip),
        )
      else
        const SizedBox.shrink(),
      Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (showContinue)
            TextButton(onPressed: () => _go(1), child: Text(strings.skipStep))
          else if (!waitsForTap) ...[
            if (_i > 0 && !widget.mandatory)
              TextButton(onPressed: () => _go(-1), child: Text(strings.back)),
            ValueListenableBuilder<bool>(
              valueListenable: step.ready ?? _always,
              builder: (_, ok, _) => FilledButton(
                onPressed: ok ? _primary : null,
                child: Text(
                  step.button ?? (last ? strings.done : strings.next),
                ),
              ),
            ),
          ],
        ],
      ),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.06),
                end: Offset.zero,
              ).animate(a),
              child: c,
            ),
          ),
          child: Container(
            key: ValueKey(_i),
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          step.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          strings.counter(_i + 1, n),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurface.withValues(alpha: 0.5),
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    step.body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.45,
                      color: colors.onSurface.withValues(alpha: 0.8),
                    ),
                  ),
                ),
                if (waitsForTap && !showContinue && _target == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, right: 8),
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                SizedBox(height: waitsForTap && !showContinue ? 10 : 4),
                // Em ecrãs estreitos os botões passam para baixo uns dos
                // outros em vez de transbordar.
                OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: buttons,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Anel que pulsa à volta do alvo e uma mão que indica onde tocar.
class _Pulse extends StatelessWidget {
  const _Pulse({required this.rect, required this.animation});
  final Rect rect;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (_, _) {
          final t = Curves.easeOutCubic.transform(animation.value);
          final grow = 4 + t * 14;
          final hand = math.sin(animation.value * math.pi * 2) * 4;
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect.inflate(grow),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18 + grow),
                    border: Border.all(
                      color: color.withValues(alpha: (1 - t) * 0.9),
                      width: 2.5,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: rect.center.dx - 4,
                top: rect.center.dy + 2 + hand,
                child: Icon(
                  Icons.touch_app_rounded,
                  size: 34,
                  color: Colors.white,
                  shadows: const [
                    Shadow(
                      color: Colors.black54,
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DimPainter extends CustomPainter {
  const _DimPainter({required this.hole, required this.color});
  final Rect? hole;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(full, Paint()..color = color);
      return;
    }
    final rr = RRect.fromRectAndRadius(h, const Radius.circular(16));
    canvas.drawPath(
      Path.combine(PathOperation.difference, full, Path()..addRRect(rr)),
      Paint()..color = color,
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.8),
    );
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.hole != hole || old.color != color;
}
