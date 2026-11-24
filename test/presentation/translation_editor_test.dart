// Editor de tradução (M5): linhas únicas, guardar, apagar e aviso ao sair
// com alterações por guardar.
import 'package:constanza_player/l10n/app_delegates.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/pages/lyrics_translation/translation_editor_page.dart';
import 'package:constanza_player/services/lyrics_translation_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _original = [
  'Night, night, night',
  'You make it right',
  'night, night,  night', // repetição (outra caixa e espaços)
  '',
  "Don't say goodbye",
];

Future<bool?> _open(WidgetTester tester) async {
  bool? result;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('pt'),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await openTranslationEditor(
              context,
              songId: '7',
              title: 'Goodbye',
              artist: 'Alok',
              original: _original,
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LyricsTranslationService.resetForTest();
    await LyricsTranslationService.init();
  });

  test('linhas únicas: sem vazias e sem repetições', () {
    expect(TranslationEditorPage.uniqueLines(_original), [
      'Night, night, night',
      'You make it right',
      "Don't say goodbye",
    ]);
  });

  testWidgets('traduz, guarda e a tradução cobre o refrão repetido', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.text('0 de 3 linhas traduzidas'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'Noite, noite');
    await tester.pump();
    expect(find.text('1 de 3 linhas traduzidas'), findsOneWidget);

    await tester.tap(find.text('English'));
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    final t = LyricsTranslationService.load('7')!;
    expect(t.lang, 'en');
    expect(t.alignTo(_original), [
      'Noite, noite',
      null,
      'Noite, noite',
      null,
      null,
    ]);
  });

  testWidgets('sair com alterações pede confirmação e não guarda', (
    tester,
  ) async {
    await _open(tester);
    await tester.enterText(find.byType(TextField).at(1), 'Tu fazes bem');
    await tester.pump();
    // Botão "voltar" do sistema.
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Sair sem guardar a tradução?'), findsOneWidget);
    await tester.tap(find.text('Sair sem guardar'));
    await tester.pumpAndSettle();
    expect(find.byType(TranslationEditorPage), findsNothing);
    expect(LyricsTranslationService.load('7'), isNull);
  });

  testWidgets('apagar remove a tradução guardada', (tester) async {
    await LyricsTranslationService.save(
      '7',
      const LyricsTranslation(
        lang: 'pt',
        lines: [TranslatedLine('You make it right', 'Tu fazes bem')],
      ),
    );
    await _open(tester);
    // Abre com o que estava guardado.
    expect(find.text('Tu fazes bem'), findsOneWidget);
    await tester.tap(find.byTooltip('Apagar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apagar').last);
    await tester.pumpAndSettle();
    expect(LyricsTranslationService.load('7'), isNull);
    expect(find.byType(TranslationEditorPage), findsNothing);
  });
}
