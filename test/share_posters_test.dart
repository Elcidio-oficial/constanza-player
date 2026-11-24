// Gera os posters de partilha em PNG (build/posters/) para os ver sem
// abrir o app: flutter test test/share_posters_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';
import 'package:constanza_player/services/share_service.dart';

Future<void> _loadFonts() async {
  final sdk = File(
    Platform.resolvedExecutable,
  ).parent.parent.parent.parent.parent.parent;
  final dir = Directory('${sdk.path}/bin/cache/artifacts/material_fonts');
  final roboto = FontLoader('Roboto');
  for (final f in ['regular', 'medium', 'bold', 'black', 'light']) {
    final file = File('${dir.path}/roboto-$f.ttf');
    if (file.existsSync()) {
      roboto.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File('${dir.path}/materialicons-regular.otf').readAsBytesSync(),
        ),
      ),
    );
  await icons.load();
}

void main() {
  testWidgets('posters de partilha', (tester) async {
    await tester.runAsync(_loadFonts);
    final cover =
        Platform.environment['POSTER_ART'] ??
        'assets/playstore/upload/feature_graphic.png';
    final art = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(
        File(cover).readAsBytesSync(),
      );
      return (await codec.getNextFrame()).image;
    }))!;
    const palette = ArtworkPalette(
      dominant: Color(0xFF123D22),
      vibrant: Color(0xFF35D35A),
      muted: Color(0xFF4E6B57),
      secondary: Color(0xFF3A7BD5),
    );
    final lyrics = [
      for (final t in [
        'Quando a noite cai sobre a cidade',
        'E as luzes dançam no teu olhar',
        'Eu guardo o tempo numa canção',
        'Que ninguém mais vai cantar',
        'Fica comigo até o sol nascer',
        'Que o resto pode esperar',
        'Ainda há tanto por dizer',
      ])
        LyricLine(text: t),
    ];
    final posters = {
      ...ShareService.debugPosters(art: art, palette: palette, lyrics: lyrics),
      ...debugMomentPosters(art: art, palette: palette),
    };
    await tester.binding.setSurfaceSize(const Size(1080, 1920));
    tester.view.devicePixelRatio = 1;
    Directory('build/posters').createSync(recursive: true);
    for (final light in [false, true]) {
      for (final e in posters.entries) {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(fontFamily: 'Roboto'),
            home: Material(
              child: RepaintBoundary(
                key: key,
                child: ShareService.debugFrame(e.value, light: light),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await precacheImage(
            const AssetImage('assets/icon/icon.png'),
            key.currentContext!,
          );
        });
        await tester.pump();
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await tester.runAsync(() async {
          // Mesmo caminho da app: captura direta em 1080×1920, sem passar
          // por uma textura maior (que falhava em GPUs móveis).
          final img = await boundary.toImage(
            pixelRatio: 1080 / boundary.size.width,
          );
          expect((img.width, img.height), (1080, 1920));
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          return data!.buffer.asUint8List();
        });
        File(
          'build/posters/${e.key}_${light ? 'claro' : 'escuro'}.png',
        ).writeAsBytesSync(bytes!);
      }
    }
  });
}
