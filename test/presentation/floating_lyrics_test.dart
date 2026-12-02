// Letra flutuante (M6): quando aparece, o que envia e quantas vezes.
// O overlay nativo é substituído por uma ponte falsa que regista chamadas.
import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/presentation/providers/floating_lyrics_provider.dart';
import 'package:constanza_player/presentation/providers/lyrics_widget_feeder.dart';
import 'package:constanza_player/services/floating_lyrics_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeBridge implements FloatingLyricsBridge {
  bool permission = true;
  bool showResult = true;
  final calls = <String>[];
  final frames = <LyricsFrame>[];
  double? lastOpacity;
  VoidCallback? closed;
  ValueChanged<double>? opacityCb;

  @override
  set onClosed(VoidCallback? cb) => closed = cb;
  @override
  set onOpacityChanged(ValueChanged<double>? cb) => opacityCb = cb;

  @override
  Future<bool> hasPermission() async => permission;
  @override
  Future<void> requestPermission() async => calls.add('request');
  @override
  Future<bool> show({required double opacity}) async {
    calls.add('show');
    lastOpacity = opacity;
    return showResult;
  }

  @override
  Future<void> hide() async => calls.add('hide');
  @override
  Future<void> update(LyricsFrame frame) async {
    calls.add('update');
    frames.add(frame);
  }

  @override
  Future<void> setOpacity(double opacity) async {
    calls.add('opacity');
    lastOpacity = opacity;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('FloatingLyricsController', () {
    late FakeBridge bridge;
    late ValueNotifier<LyricsFrame> frames;
    late FloatingLyricsController c;

    setUp(() {
      bridge = FakeBridge();
      frames = ValueNotifier(const LyricsFrame(current: 'A', next: 'B'));
      c = FloatingLyricsController(bridge, frames);
    });

    test('com a app à frente não aparece (a letra já está no ecrã)', () async {
      await c.setEnabled(true);
      expect(bridge.calls, isNot(contains('show')));
    });

    test('em segundo plano aparece já com a linha atual', () async {
      await c.setEnabled(true);
      await c.onLifecycle(AppLifecycleState.paused);
      expect(bridge.calls, ['show', 'update']);
      expect(bridge.frames.single.current, 'A');
      // Volta à app: esconde.
      await c.onLifecycle(AppLifecycleState.resumed);
      expect(bridge.calls.last, 'hide');
    });

    test('só envia quando a linha muda — e só com o overlay visível', () async {
      frames.value = const LyricsFrame(current: 'X');
      expect(bridge.calls, isEmpty);
      await c.setEnabled(true);
      await c.onLifecycle(AppLifecycleState.paused);
      bridge.calls.clear();
      frames.value = const LyricsFrame(current: 'C');
      frames.value = const LyricsFrame(current: 'C'); // igual: sem envio
      expect(bridge.calls, ['update']);
    });

    test('sem permissão: pede-a, fica desligada e marcada', () async {
      bridge.permission = false;
      expect(await c.setEnabled(true), isFalse);
      expect(bridge.calls, ['request']);
      expect(c.state.enabled, isFalse);
      expect(c.state.blocked, isTrue);
    });

    test('o sistema recusa mostrar (ex.: MIUI): marca bloqueado', () async {
      bridge.showResult = false;
      await c.setEnabled(true);
      await c.onLifecycle(AppLifecycleState.paused);
      expect(c.state.blocked, isTrue);
      expect(c.isShowing, isFalse);
      expect(bridge.calls, isNot(contains('update')));
    });

    test('o X do overlay desliga a função e não volta sozinha', () async {
      await c.setEnabled(true);
      await c.onLifecycle(AppLifecycleState.paused);
      bridge.closed!();
      expect(c.state.enabled, isFalse);
      await c.onLifecycle(AppLifecycleState.resumed);
      bridge.calls.clear();
      await c.onLifecycle(AppLifecycleState.paused);
      expect(bridge.calls, isEmpty);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool(FloatingLyricsController.kEnabled), isFalse);
    });

    test('opacidade: limites, envio ao vivo e persistência', () async {
      await c.setEnabled(true);
      await c.onLifecycle(AppLifecycleState.paused);
      await c.setOpacity(0.05);
      expect(c.state.opacity, FloatingLyricsController.minOpacity);
      expect(bridge.lastOpacity, FloatingLyricsController.minOpacity);
      // Mudada no próprio overlay: guarda, mas não a reenvia.
      bridge.calls.clear();
      bridge.opacityCb!(0.7);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.opacity, 0.7);
      expect(bridge.calls, isEmpty);
      final p = await SharedPreferences.getInstance();
      expect(p.getDouble(FloatingLyricsController.kOpacity), 0.7);
    });

    test('preferências guardadas são lidas ao arrancar', () async {
      SharedPreferences.setMockInitialValues({
        FloatingLyricsController.kEnabled: true,
        FloatingLyricsController.kOpacity: 0.5,
      });
      final d = FloatingLyricsController(FakeBridge(), null);
      await d.load();
      expect(d.state.enabled, isTrue);
      expect(d.state.opacity, 0.5);
    });
  });

  group('LyricsWidgetFeeder → frame', () {
    LyricsWidgetFeeder feeder() {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container.read(
        Provider(
          (ref) => LyricsWidgetFeeder(
            ref,
            pushToWidget: false,
            titleOf: () => 'Goodbye',
          ),
        ),
      );
    }

    const lines = [
      LyricLine(timestamp: Duration(seconds: 10), text: 'Stay one more night'),
      LyricLine(timestamp: Duration(seconds: 14), text: 'Night, night'),
      LyricLine(timestamp: Duration(seconds: 18), text: 'You make it right'),
    ];

    test('linha atual, seguinte e traduções', () {
      final f = feeder()
        ..debugLoad(
          lines,
          translations: ['Fica mais uma noite', null, 'Tu fazes bem'],
        )
        ..debugTick(const Duration(seconds: 11));
      expect(
        f.frame.value,
        const LyricsFrame(
          current: 'Stay one more night',
          next: 'Night, night',
          currentTr: 'Fica mais uma noite',
          title: 'Goodbye',
          after: ['You make it right'],
        ),
      );
      f.debugTick(const Duration(seconds: 19));
      expect(f.frame.value.before, ['Stay one more night', 'Night, night']);
      expect(f.frame.value.after, isEmpty);
    });

    test('introdução: ♪ e a primeira linha a seguir', () {
      final f = feeder()
        ..debugLoad(lines)
        ..debugTick(const Duration(seconds: 2));
      expect(f.frame.value.current, '♪');
      expect(f.frame.value.next, 'Stay one more night');
    });

    test('sem letra: só o título', () {
      final f = feeder()
        ..debugLoad(const [])
        ..debugTick(Duration.zero);
      expect(f.frame.value, const LyricsFrame(title: 'Goodbye'));
    });

    test('a cada posição dentro da mesma linha não há frame novo', () {
      final f = feeder()..debugLoad(lines);
      var n = 0;
      f.frame.addListener(() => n++);
      for (var ms = 10000; ms < 14000; ms += 100) {
        f.debugTick(Duration(milliseconds: ms));
      }
      expect(n, 1, reason: '40 posições, 1 linha → 1 mensagem');
    });
  });
}
