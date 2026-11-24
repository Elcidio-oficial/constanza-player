import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/presentation/providers/lyrics_provider.dart';
import 'package:constanza_player/presentation/widgets/lyrics_fx/lyric_line_fx.dart';
import 'package:constanza_player/presentation/widgets/lyrics_fx/lyrics_style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Duration ms(int v) => Duration(milliseconds: v);

void main() {
  group('normalizeTimestamps', () {
    test('interpola linhas sem tempo entre duas marcadas', () {
      expect(normalizeTimestamps([ms(1000), null, null, ms(4000)]), [
        ms(1000),
        ms(2000),
        ms(3000),
        ms(4000),
      ]);
    });

    test('descarta tempos que não sobem e preenche o buraco', () {
      expect(normalizeTimestamps([ms(1000), ms(500), ms(3000)]), [
        ms(1000),
        ms(2000),
        ms(3000),
      ]);
    });

    test('linhas antes da primeira marca distribuem-se desde 0', () {
      expect(normalizeTimestamps([null, ms(2000)]), [ms(1000), ms(2000)]);
    });

    test('linhas finais sem marca ficam sem tempo', () {
      expect(normalizeTimestamps([ms(1000), null]), [ms(1000), null]);
    });
  });

  group('LyricsState', () {
    const lines = [
      LyricLine(timestamp: Duration(seconds: 1), text: 'a'),
      LyricLine(timestamp: Duration(seconds: 3), text: 'b'),
    ];

    test('ajuste positivo adianta a linha', () {
      const s = LyricsState(lines: lines, offsetMs: 600);
      expect(s.currentLineIndex(ms(2500)), 1);
      expect(const LyricsState(lines: lines).currentLineIndex(ms(2500)), 0);
    });

    test('lineProgress vai de 0 a 1 entre linhas', () {
      const s = LyricsState(lines: lines);
      expect(s.lineProgress(0, ms(1000)), 0);
      expect(s.lineProgress(0, ms(2000)), closeTo(0.5, 1e-9));
      expect(s.lineProgress(0, ms(9000)), 1);
    });
  });

  group('LyricsStyle.ensureContrast', () {
    test('escurece no claro e clareia no escuro', () {
      const c = Color(0xFFFFC857);
      expect(
        HSLColor.fromColor(
          LyricsStyle.ensureContrast(c, dark: false),
        ).lightness,
        lessThanOrEqualTo(0.42 + 1e-6),
      );
      expect(
        HSLColor.fromColor(
          LyricsStyle.ensureContrast(const Color(0xFF101030), dark: true),
        ).lightness,
        greaterThanOrEqualTo(0.66 - 1e-6),
      );
    });
  });

  // Todas as combinações movimento × efeito desenham sem erros, com o
  // relógio a andar (karaoke/palavras/brilho/pulso reconstroem por frame) e
  // com a linha a mudar (animações implícitas a correr).
  for (final motion in LyricsMotion.values) {
    for (final effect in LyricsEffect.values) {
      testWidgets('desenha ${motion.name} + ${effect.name}', (tester) async {
        final clock = ValueNotifier(Duration.zero);
        var current = 1;
        late StateSetter setOuter;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setOuter = setState;
                  return ListView(
                    children: [
                      for (var i = 0; i < 4; i++)
                        SizedBox(
                          width: 300,
                          child: LyricLineFx(
                            text:
                                'Linha número $i com várias palavras para quebrar',
                            offset: i - current,
                            style: LyricsStyle(motion: motion, effect: effect),
                            baseColor: Colors.white,
                            focusColor: Colors.amber,
                            fontSize: 22,
                            clock: i == current ? clock : null,
                            progressOf: (p) =>
                                (p.inMilliseconds / 2000).clamp(0.0, 1.0),
                            pulseOf: (p) => 0.5,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        for (var t = 0; t <= 2000; t += 250) {
          clock.value = ms(t);
          await tester.pump(const Duration(milliseconds: 16));
        }
        setOuter(() => current = 2);
        await tester.pump(const Duration(milliseconds: 100));
        clock.value = ms(2500);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        clock.dispose();
      });
    }
  }
}
