// Renderiza o onboarding em tamanho de telemóvel (build/screens/) e falha
// se algum passo transbordar: flutter test test/onboarding_render_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/pages/onboarding/onboarding_page.dart';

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

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  });
  Directory('build/screens').createSync(recursive: true);
  File('build/screens/$name.png').writeAsBytesSync(bytes!);
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('onboarding ${dark ? 'escuro' : 'claro'}', (tester) async {
      await tester.runAsync(_loadFonts);
      await tester.binding.setSurfaceSize(const Size(400, 860));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 860);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('pt'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: ThemeData(
              fontFamily: 'Roboto',
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: OnboardingPage(onComplete: () {}),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final mode = dark ? 'escuro' : 'claro';
      await _shot(tester, key, 'onboarding_1_$mode');
      for (var i = 2; i <= 3; i++) {
        await tester.tap(find.byType(FilledButton));
        for (var f = 0; f < 12; f++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        await _shot(tester, key, 'onboarding_${i}_$mode');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
