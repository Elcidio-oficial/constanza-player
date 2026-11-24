import 'dart:io';
import 'dart:ui' as ui;

import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/pages/idle/idle_styles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:constanza_player/l10n/app_delegates.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Desenha os 10 estilos do ecrã de repouso no tamanho de um telefone:
/// nenhum pode transbordar nem lançar erros. Com `IDLE_SHOTS=<pasta>`,
/// guarda também um PNG de cada um para revisão visual.
void main() {
  final out = Platform.environment['IDLE_SHOTS'];
  final fonts = Platform.environment['IDLE_FONTS'];

  // Para a revisão visual: Roboto real em vez da fonte de blocos dos testes.
  setUpAll(() async {
    if (fonts == null) return;
    final loader = FontLoader('Roboto');
    for (final w in ['thin', 'light', 'regular', 'medium', 'bold', 'black']) {
      final f = File('$fonts/roboto-$w.ttf');
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      }
    }
    await loader.load();
    final icons = File('$fonts/materialicons-regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(ByteData.sublistView(icons.readAsBytesSync())),
          ))
          .load();
    }
  });

  Song song(String id, String t, String a) => Song(
    id: id,
    title: t,
    artist: a,
    album: 'Viagens',
    duration: const Duration(minutes: 3, seconds: 12),
    uri: '',
    filePath: '',
  );

  for (final style in IdleStyle.values) {
    testWidgets('ecrã de repouso: ${style.name}', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            locale: const Locale('pt'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) {
                final l10n = AppLocalizations.of(context);
                final d = IdleData(
                  song: song('0', 'Dando Love', 'Anselmo Ralph, Gaab'),
                  isPlaying: true,
                  progress: 0.42,
                  position: '1:21',
                  duration: '3:12',
                  next: [
                    song('2', 'Unstoppable', 'broke./Cesqeaux'),
                    song('3', 'In My Mind', 'Dynoro, Gigi D\'Agostino'),
                    song('4', 'All Of The Lights', 'Kanye West'),
                  ],
                  now: DateTime(2026, 11, 20, 7, 54),
                  locale: 'pt',
                  vibrant: const Color(0xFF7B5CD6),
                  accent: const Color(0xFFB49CFF),
                  ground: const Color(0xFF120E1F),
                  l10n: l10n,
                );
                return Scaffold(
                  body: RepaintBoundary(
                    key: key,
                    child: IdleStyleView(style: style, data: d),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);

      // O ecrã não hiberna e anda no bolso: nada no estilo pode reagir a
      // toques (play/pausa/saltar/seek acidentais). Só mostra o progresso.
      final view = find.byType(IdleStyleView);
      for (final t in [InkResponse, InkWell, GestureDetector, Slider]) {
        expect(
          find.descendant(of: view, matching: find.byType(t)),
          findsNothing,
          reason: '${style.name} não pode ter $t',
        );
      }
      expect(
        find.descendant(of: view, matching: find.textContaining('3:12')),
        findsWidgets,
        reason: '${style.name} tem de mostrar a linha do tempo',
      );

      if (out != null) {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await tester.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 1);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          return data!.buffer.asUint8List();
        });
        File('$out/${style.index}_${style.name}.png').writeAsBytesSync(bytes!);
      }
    });
  }
}
