// Fundos da letra (M4): coleção de gradientes, disco cromático,
// persistência e backup das novas preferências.
import 'package:constanza_player/core/theme/color_contrast.dart';
import 'package:constanza_player/l10n/app_delegates.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';
import 'package:constanza_player/presentation/widgets/color_wheel.dart';
import 'package:constanza_player/presentation/widgets/lyrics_fx/lyrics_grounds.dart';
import 'package:constanza_player/presentation/widgets/lyrics_fx/lyrics_style.dart';
import 'package:constanza_player/presentation/widgets/lyrics_fx/lyrics_style_sheet.dart';
import 'package:constanza_player/services/backup_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('LyricsGradients', () {
    test('16 gradientes, nenhum repetido', () {
      expect(LyricsGradients.all, hasLength(16));
      final keys = LyricsGradients.all.map((g) => g.join(',')).toSet();
      expect(keys, hasLength(16));
      // Nem dois com a mesma cor de partida (o que mais se vê na miniatura).
      expect(LyricsGradients.all.map((g) => g.first).toSet(), hasLength(16));
    });

    test('todas as paragens ficam ≥ 3:1 com texto branco', () {
      for (var i = 0; i < LyricsGradients.all.length; i++) {
        for (final c in LyricsGradients.preset(i)) {
          expect(
            ColorContrast.ratio(c, Colors.white),
            greaterThanOrEqualTo(LyricsGradients.minContrast - 0.01),
            reason: 'gradiente $i: $c',
          );
        }
      }
    });

    test('índice fora do intervalo não rebenta (preferência antiga)', () {
      expect(LyricsGradients.preset(99), hasLength(3));
      expect(LyricsGradients.preset(-3), hasLength(3));
    });

    test('lyricsGroundColors: capa = null; restantes legíveis', () {
      List<Color>? of(LyricsGround g) => lyricsGroundColors(
        ground: g,
        preset: 4,
        customA: 0xFFFFFF00, // amarelo puro: tem de ser escurecido
        customB: 0xFF000000,
        palette: const ArtworkPalette(
          dominant: Color(0xFF203040),
          vibrant: Color(0xFFFFD000),
          muted: Color(0xFF506070),
        ),
      );
      expect(of(LyricsGround.artwork), isNull);
      for (final g in [
        LyricsGround.cover,
        LyricsGround.preset,
        LyricsGround.custom,
      ]) {
        for (final c in of(g)!) {
          expect(ColorContrast.ratio(c, Colors.white), greaterThan(2.99));
        }
      }
    });
  });

  group('ColorWheel', () {
    test('ponto ↔ (matiz, saturação) é reversível', () {
      for (final (h, s) in [
        (0.0, 1.0),
        (90.0, 0.5),
        (200.0, 0.8),
        (330.0, 0.2),
      ]) {
        final p = ColorWheel.pointFor(h, s, 240);
        final (h2, s2) = ColorWheel.hueSatAt(p, 240);
        expect(h2, closeTo(h, 0.01));
        expect(s2, closeTo(s, 0.01));
      }
    });

    test('fora do disco satura em 1 (não passa do bordo)', () {
      final (_, s) = ColorWheel.hueSatAt(const Offset(500, 120), 240);
      expect(s, 1);
    });

    testWidgets('folha abre com cor muito escura e devolve a escolha', (
      tester,
    ) async {
      Color? picked;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('pt'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => picked = await showColorWheelSheet(
                  context,
                  // Brilho 0,04: abaixo do mínimo do controlo (0,15).
                  initial: const Color(0xFF0A0A0A),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Toca no disco (lado direito = matiz ~0°, vermelho) e aplica.
      final wheel = tester.getRect(find.byType(ColorWheel));
      await tester.tapAt(Offset(wheel.right - 6, wheel.center.dy));
      await tester.pump();
      await tester.tap(find.text('Aplicar'));
      await tester.pumpAndSettle();
      expect(picked, isNotNull);
      final hsv = HSVColor.fromColor(picked!);
      expect(hsv.saturation, greaterThan(0.9));
      expect(hsv.hue < 10 || hsv.hue > 350, isTrue, reason: '${hsv.hue}');
    });
  });

  group('preferências', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('chão e cores sobrevivem a reiniciar a app', () async {
      final a = LyricsStyleNotifier();
      await Future<void>.delayed(Duration.zero);
      await a.update(
        a.state.copyWith(
          ground: LyricsGround.custom,
          groundPreset: 7,
          groundA: 0xFF112233,
          groundB: 0xFF445566,
          colorMode: LyricsColorMode.custom,
          customColor: 0xFF13579B,
        ),
      );
      final b = LyricsStyleNotifier();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(b.state.ground, LyricsGround.custom);
      expect(b.state.groundPreset, 7);
      expect(b.state.groundA, 0xFF112233);
      expect(b.state.groundB, 0xFF445566);
      expect(b.state.customColor, 0xFF13579B);
    });

    test('valores por omissão mantêm o fundo clássico (sem surpresas)', () {
      expect(const LyricsStyle().ground, LyricsGround.artwork);
    });

    test('o backup inclui todas as preferências do estilo das letras', () {
      for (final k in LyricsStyleNotifier.prefKeys) {
        expect(BackupService.exportedKeys, contains(k));
      }
    });
  });

  testWidgets('folha de estilo desenha com chão em gradiente (tema claro)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'lyrics_ground_v1': 'preset',
      'lyrics_ground_preset_v1': 4,
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.light),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('pt'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showLyricsStyleSheet(context),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    final list = find.byType(ListView).first;
    await tester.dragUntilVisible(
      find.text('COR DO FUNDO'),
      list,
      const Offset(0, -300),
    );
    expect(find.text('COR DO FUNDO'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Capa + cor'),
      list,
      const Offset(0, -200),
    );
    // "Criar" mostra as duas cores editáveis no disco.
    // Fixa a lista agora: ao arrastar, "Capa + cor" sai do ecrã.
    final grounds = find.byWidget(
      tester.widget(
        find
            .ancestor(
              of: find.text('Capa + cor'),
              matching: find.byType(ListView),
            )
            .first,
      ),
    );
    await tester.dragUntilVisible(
      find.text('Criar'),
      grounds,
      const Offset(-400, 0),
    );
    await tester.tap(find.text('Criar'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Cor do topo'), findsOneWidget);
    expect(find.text('Cor da base'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      lyricsDarkScheme(ThemeData().colorScheme).brightness,
      Brightness.dark,
    );
  });
}
