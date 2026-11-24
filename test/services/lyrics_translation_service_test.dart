// Traduções de letras pelo utilizador (M5): alinhamento pelo texto,
// persistência e backup (campo aditivo, compatível com apps antigas).
import 'dart:convert';

import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/services/backup_service.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/lyrics_translation_service.dart';
import 'package:constanza_player/services/settings_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tl = TranslatedLine.new;

Song _song(String id, String title, String artist) => Song(
  id: id,
  title: title,
  artist: artist,
  album: '',
  duration: const Duration(seconds: 200),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsStorageService.init();
    await SettingsStorageService.safePrefs.clear();
    await LyricsService.init();
    LyricsTranslationService.resetForTest();
    await LyricsTranslationService.init();
  });

  group('align', () {
    test('encaixa pelo texto, não pelo índice (letra editada depois)', () {
      final t = [_tl('Stay one more night', 'Fica mais uma noite')];
      // Foi inserida uma linha antes: pelo índice, a tradução ficaria errada.
      final out = LyricsTranslationService.align([
        'Bye, bye, bye',
        'Stay one more night',
      ], t);
      expect(out, [null, 'Fica mais uma noite']);
    });

    test('ignora maiúsculas e espaços a mais', () {
      final out = LyricsTranslationService.align(
        ['  you  MAKE it right '],
        [_tl('You make it right', 'Tu fazes bem')],
      );
      expect(out, ['Tu fazes bem']);
    });

    test('refrão traduzido uma vez fica traduzido em todas as repetições', () {
      final out = LyricsTranslationService.align(
        ['Night, night', 'Love me', 'Night, night', 'Night, night'],
        [_tl('Night, night', 'Noite, noite'), _tl('Love me', 'Ama-me')],
      );
      expect(out, ['Noite, noite', 'Ama-me', 'Noite, noite', 'Noite, noite']);
    });

    test('repetições com traduções diferentes consomem-se por ordem', () {
      final out = LyricsTranslationService.align(
        ['Hey', 'Hey', 'Hey'],
        [_tl('Hey', 'Olá'), _tl('Hey', 'Ei')],
      );
      expect(out, ['Olá', 'Ei', 'Ei']);
    });

    test('tradução vazia conta como sem tradução', () {
      final out = LyricsTranslationService.align(['A'], [_tl('A', '   ')]);
      expect(out, [null]);
    });
  });

  group('persistência', () {
    test('guarda, lê e apaga', () async {
      const t = LyricsTranslation(
        lang: 'pt',
        lines: [TranslatedLine('Hello', 'Olá')],
      );
      await LyricsTranslationService.save('9', t);
      expect(LyricsTranslationService.load('9')!.lines, t.lines);
      expect(LyricsTranslationService.allSongIds(), ['9']);
      await LyricsTranslationService.delete('9');
      expect(LyricsTranslationService.load('9'), isNull);
    });

    test('guardar uma tradução vazia apaga a anterior', () async {
      await LyricsTranslationService.save(
        '9',
        const LyricsTranslation(lang: 'pt', lines: [TranslatedLine('A', 'B')]),
      );
      await LyricsTranslationService.save(
        '9',
        const LyricsTranslation(lang: 'pt', lines: [TranslatedLine('A', '')]),
      );
      expect(LyricsTranslationService.allSongIds(), isEmpty);
    });

    test('JSON corrompido não rebenta', () async {
      await SharedPreferences.getInstance().then(
        (p) => p.setString('lyrics_tr_v1_5', '{nope'),
      );
      expect(LyricsTranslationService.load('5'), isNull);
    });

    test('modo por omissão é original + tradução; guarda a escolha', () async {
      expect(LyricsTranslationService.loadMode(), TranslationMode.both);
      await LyricsTranslationService.saveMode(TranslationMode.only);
      expect(LyricsTranslationService.loadMode(), TranslationMode.only);
    });
  });

  group('backup', () {
    test('ida e volta reassocia a tradução noutro aparelho', () async {
      await LyricsTranslationService.save(
        '7',
        const LyricsTranslation(
          lang: 'pt',
          lines: [TranslatedLine('Hello', 'Olá')],
        ),
      );
      final exported = BackupService.translationsPayload([
        _song('7', 'Greeting', 'Band'),
      ]);
      expect(exported.single['title'], 'Greeting');

      // "Outro aparelho": sem nada guardado, a mesma música tem o ID 42.
      await LyricsTranslationService.delete('7');
      final r = await BackupService.importFromString(
        jsonEncode({
          'meta': {'format': 2},
          'data': {},
          'translations': exported,
        }),
        [_song('42', 'Greeting', 'Band')],
      );
      expect(r!.translations, 1);
      expect(LyricsTranslationService.load('42')!.lines.single.text, 'Olá');
    });

    test('backup v2 sem traduções continua a restaurar', () async {
      final r = await BackupService.importFromString(
        jsonEncode({
          'meta': {'format': 2},
          'data': {},
        }),
        const [],
      );
      expect(r, isNotNull);
      expect(r!.translations, 0);
    });

    test('entrada inválida é ignorada, não aborta o restauro', () async {
      final r = await BackupService.importFromString(
        jsonEncode({
          'meta': {'format': 2},
          'data': {},
          'translations': [
            {'id': '1', 'lang': 3},
            'lixo',
            {
              'id': '1',
              'title': 'T',
              'artist': 'A',
              'lang': 'es',
              'lines': [
                {'o': 'Hi', 't': 'Hola'},
              ],
            },
          ],
        }),
        [_song('1', 'T', 'A')],
      );
      expect(r!.translations, 1);
    });

    test('a versão do formato não sobe (apps antigas abrem o ficheiro)', () {
      // Uma app 1.8.2 rejeita format > 2. As traduções são campo aditivo.
      expect(BackupService.formatVersion, 2);
    });

    test('o modo de visualização da tradução entra no backup', () {
      expect(
        BackupService.exportedKeys,
        contains(LyricsTranslationService.modeKey),
      );
    });
  });
}
