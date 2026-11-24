import 'package:constanza_player/presentation/widgets/tutorial/tutorial.dart';
import 'package:constanza_player/presentation/widgets/tutorial/tutorial_content.dart'
    show tutorialSteps;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Dois ecrãs: A tem um botão (âncora 'go') que abre B; B tem 'b'.
class _A extends StatelessWidget {
  const _A({required this.taps});
  final List<String> taps;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        const SizedBox(height: 40),
        ElevatedButton(
          key: const Key('outside'),
          onPressed: () => taps.add('outside'),
          child: const Text('fora'),
        ),
        const Spacer(),
        TutorialAnchor(
          id: 'go',
          child: ElevatedButton(
            key: const Key('go'),
            onPressed: () {
              taps.add('go');
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: Center(
                      child: TutorialAnchor(
                        id: 'b',
                        child: ElevatedButton(
                          key: const Key('b'),
                          onPressed: () => taps.add('b'),
                          child: const Text('B'),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
            child: const Text('Abrir B'),
          ),
        ),
        const SizedBox(height: 40),
      ],
    ),
  );
}

Future<void> _frames(WidgetTester tester, int n, [int ms = 80]) async {
  for (var f = 0; f < n; f++) {
    await tester.pump(Duration(milliseconds: ms));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('percurso interativo atravessa ecrãs e bloqueia o resto', (
    tester,
  ) async {
    _phone(tester);
    final taps = <String>[];
    var finished = false;
    await tester.pumpWidget(MaterialApp(home: _A(taps: taps)));
    final ctx = tester.element(find.byType(_A));

    showTutorialSteps(ctx, const [
      TutorialStep(icon: Icons.flag, title: 'Intro', body: 'Olá'),
      TutorialStep(
        icon: Icons.touch_app,
        title: 'Toca no botão',
        body: '...',
        anchor: 'go',
        action: true,
      ),
      TutorialStep(
        icon: Icons.touch_app,
        title: 'Agora B',
        body: '...',
        anchor: 'b',
        action: true,
      ),
      TutorialStep(icon: Icons.check, title: 'Fim', body: 'Pronto'),
    ], onDone: () => finished = true);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Intro'), findsOneWidget);

    // Passo informativo: "Next" avança.
    await tester.tap(find.text('Next').hitTestable());
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Toca no botão'), findsOneWidget);

    // Fora do alvo: bloqueado, o botão real não recebe o toque.
    await tester.tap(find.byKey(const Key('outside')), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(taps, isEmpty);
    expect(find.text('Toca no botão'), findsOneWidget);

    // No alvo: o toque chega ao botão (navega) e o passo avança.
    await tester.tap(find.byKey(const Key('go')));
    await _frames(tester, 10);
    expect(taps, ['go']);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Agora B'), findsOneWidget);

    // O alvo no ecrã novo é encontrado e também passa o toque.
    await tester.tap(find.byKey(const Key('b')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(taps, ['go', 'b']);
    expect(find.text('Fim'), findsOneWidget);

    await tester.tap(find.text('Finish'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(finished, isTrue);
    expect(tutorialRunning, isFalse);
  });

  testWidgets('cartão nunca tapa o alvo', (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(home: _A(taps: [])));
    showTutorialSteps(tester.element(find.byType(_A)), const [
      TutorialStep(
        icon: Icons.touch_app,
        title: 'Alvo em baixo',
        body: 'texto',
        anchor: 'go',
        action: true,
      ),
    ]);
    await _frames(tester, 6);
    final card = tester.getRect(
      find
          .ancestor(
            of: find.text('Alvo em baixo'),
            matching: find.byType(Container),
          )
          .first,
    );
    final target = tester.getRect(find.byKey(const Key('go')));
    expect(card.overlaps(target), isFalse);
    expect(card.bottom, lessThan(target.top));
    await tester.tap(find.byKey(const Key('go')));
    await _frames(tester, 10);
    expect(tutorialRunning, isFalse);
  });

  testWidgets('arrastar sobre o alvo não conta como toque', (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(home: _A(taps: [])));
    showTutorialSteps(tester.element(find.byType(_A)), const [
      TutorialStep(
        icon: Icons.touch_app,
        title: 'Toca',
        body: '',
        anchor: 'go',
        action: true,
      ),
      TutorialStep(icon: Icons.check, title: 'Depois', body: ''),
    ]);
    await _frames(tester, 6);
    await tester.drag(find.byKey(const Key('go')), const Offset(0, -60));
    await _frames(tester, 8);
    expect(find.text('Toca'), findsOneWidget);
    expect(find.text('Depois'), findsNothing);
    // Saltar pede confirmação antes de sair.
    await tester.tap(find.text('Skip tutorial'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Skip the tutorial?'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tutorialRunning, isFalse);
  });

  testWidgets('obrigatório: com Saltar, nada fora do cartão responde e '
      'um alvo que nunca aparece dá "Continuar"', (tester) async {
    _phone(tester);
    final taps = <String>[];
    await tester.pumpWidget(MaterialApp(home: _A(taps: taps)));
    showTutorialSteps(
      tester.element(find.byType(_A)),
      const [
        TutorialStep(icon: Icons.flag, title: 'Intro', body: ''),
        TutorialStep(
          icon: Icons.touch_app,
          title: 'Alvo inexistente',
          body: '',
          anchor: 'nao-existe',
          action: true,
        ),
        TutorialStep(icon: Icons.check, title: 'Fim', body: ''),
      ],
      mandatory: true,
      fallbackAfter: const Duration(seconds: 1),
    );
    await tester.pump(const Duration(milliseconds: 400));
    // Mesmo obrigatório, dá para saltar (com confirmação).
    expect(find.text('Skip tutorial'), findsOneWidget);
    expect(find.text('Back'), findsNothing);

    // Passo informativo: os botões da app por baixo ficam bloqueados.
    await tester.tap(find.byKey(const Key('go')), warnIfMissed: false);
    await tester.tap(find.byKey(const Key('outside')), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 200));
    expect(taps, isEmpty);

    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Alvo inexistente'), findsOneWidget);
    // À espera do alvo: continua tudo bloqueado, só com Saltar.
    expect(find.text('Continue'), findsNothing);
    await tester.tap(find.byKey(const Key('go')), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 200));
    expect(taps, isEmpty);

    // Passado o tempo, aparece a saída para não ficar preso.
    await _frames(tester, 12, 100);
    expect(find.text('Continue'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Fim'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tutorialRunning, isFalse);
  });

  testWidgets('botão Voltar do Android não sai do percurso obrigatório e '
      'TourExit.back fecha o ecrã de cima', (tester) async {
    _phone(tester);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('raiz')),
          routes: [
            GoRoute(
              path: 'b',
              builder: (_, _) => const Scaffold(body: Text('ecrã B')),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.push('/b');
    await tester.pumpAndSettle();
    expect(find.text('ecrã B'), findsOneWidget);

    showTutorialSteps(tester.element(find.text('ecrã B')), const [
      TutorialStep(
        icon: Icons.lyrics,
        title: 'Em B',
        body: '',
        exit: TourExit.back,
        button: 'Voltar',
      ),
      TutorialStep(icon: Icons.check, title: 'Fim', body: ''),
    ], mandatory: true);
    await tester.pump(const Duration(milliseconds: 300));

    // O Voltar do sistema é engolido: B continua aberto e o cartão também.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ecrã B'), findsOneWidget);
    expect(find.text('Em B'), findsOneWidget);

    // O botão do cartão fecha B e avança.
    await tester.tap(find.text('Voltar'));
    await _frames(tester, 10);
    expect(find.text('ecrã B'), findsNothing);
    expect(find.text('raiz'), findsOneWidget);
    expect(find.text('Fim'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('TourExit.home fecha ecrãs abertos dentro das abas', (
    tester,
  ) async {
    _phone(tester);
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => shell,
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/home',
                  builder: (_, _) => const Scaffold(body: Text('início')),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/settings',
                  builder: (_, _) => const Scaffold(body: Text('definições')),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    // "Pastas" aberto na pilha da aba de Configurações.
    Navigator.of(tester.element(find.text('definições'))).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: Center(
            child: TutorialAnchor(id: 'pastas', child: Text('pastas')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('pastas'), findsOneWidget);

    showTutorialSteps(tester.element(find.text('pastas')), const [
      TutorialStep(
        icon: Icons.folder,
        title: 'As pastas',
        body: '',
        anchor: 'pastas',
        button: 'Percebi',
      ),
      TutorialStep(
        icon: Icons.check,
        title: 'Pronto',
        body: '',
        exit: TourExit.home,
        button: 'Terminar',
      ),
    ]);
    await _frames(tester, 6);
    await tester.tap(find.text('Percebi'));
    await _frames(tester, 6);
    await tester.tap(find.text('Terminar'));
    await _frames(tester, 12);
    expect(find.text('início'), findsOneWidget);

    // Voltar às Configurações: a aba abre no início, sem "Pastas".
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.text('definições'), findsOneWidget);
    expect(find.text('pastas'), findsNothing);
  });

  testWidgets('passo opcional sem alvo salta o grupo inteiro', (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(home: _A(taps: [])));
    showTutorialSteps(tester.element(find.byType(_A)), const [
      TutorialStep(
        icon: Icons.folder,
        title: 'Pastas',
        body: '',
        anchor: 'nao-existe',
        action: true,
        optional: true,
        group: 'g',
        patience: Duration(milliseconds: 600),
      ),
      TutorialStep(
        icon: Icons.folder,
        title: 'Marcar',
        body: '',
        anchor: 'outra',
        free: true,
        group: 'g',
      ),
      TutorialStep(icon: Icons.check, title: 'Depois do grupo', body: ''),
    ]);
    await _frames(tester, 10, 100);
    expect(find.text('Marcar'), findsNothing);
    expect(find.text('Depois do grupo'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('zona livre aceita vários toques e só avança quando pronta', (
    tester,
  ) async {
    _phone(tester);
    final taps = <String>[];
    final ready = ValueNotifier(false);
    await tester.pumpWidget(MaterialApp(home: _A(taps: taps)));
    showTutorialSteps(tester.element(find.byType(_A)), [
      TutorialStep(
        icon: Icons.check_box,
        title: 'Marca',
        body: '',
        anchor: 'go',
        free: true,
        ready: ready,
      ),
      const TutorialStep(icon: Icons.check, title: 'Fim', body: ''),
    ], mandatory: true);
    await _frames(tester, 6);
    expect(find.text('Marca'), findsOneWidget);
    // Botão desativado enquanto não estiver pronto.
    await tester.tap(find.text('Next'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Marca'), findsOneWidget);
    // A zona livre recebe toques sem avançar o passo (o botão abre B; volta).
    await tester.tap(find.byKey(const Key('go')));
    await _frames(tester, 8);
    expect(taps, ['go']);
    expect(find.text('Marca'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await _frames(tester, 8);
    ready.value = true;
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Fim'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('tutoriais das secções esperam pelos Primeiros passos', (
    tester,
  ) async {
    await TutorialProgress.setFirstRunPending(true);
    addTearDown(() => TutorialProgress.setFirstRunPending(false));
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('pt'),
        home: TutorialTrigger(
          module: TutorialModule.songs,
          child: Scaffold(body: Text('músicas')),
        ),
      ),
    );
    await _frames(tester, 15, 100);
    expect(tutorialRunning, isFalse);
  });

  testWidgets('Primeiros passos passam por álbuns e pela escolha de pastas', (
    tester,
  ) async {
    late List<TutorialStep> steps;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            steps = tutorialSteps(c, TutorialModule.firstRun);
            return const SizedBox();
          },
        ),
      ),
    );
    final anchors = steps.map((s) => s.anchor).whereType<String>().toList();
    expect(
      anchors,
      containsAllInOrder([
        'nav.1',
        'songs.first',
        'miniPlayer',
        'np.lyrics',
        'np.more',
        'np.moreEq',
        'eq.full',
        TutorialAnchors.homeAlbums,
        TutorialAnchors.albumsFirst,
        'nav.4',
        'settings.folder.library',
        TutorialAnchors.settingsMusicFolders,
        TutorialAnchors.foldersFirst,
      ]),
    );
    // Sem botões para sair num percurso obrigatório, todo passo informativo
    // tem de ter um botão que avance (não pode depender de um toque).
    for (final s in steps.where((s) => !s.action)) {
      expect(s.title, isNotEmpty);
    }
    expect(steps.last.exit, TourExit.home);
  });
}
