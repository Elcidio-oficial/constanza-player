import 'dart:convert';

import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/services/backup_service.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/settings_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _backup(
  Map<String, dynamic> data, {
  Object format = 1,
  List<Map<String, dynamic>>? lyrics,
}) => jsonEncode({
  'meta': {'format': format},
  'data': data,
  'lyrics': ?lyrics,
});

Song _song(String id, String title, String artist, {int secs = 200}) => Song(
  id: id,
  title: title,
  artist: artist,
  album: '',
  duration: Duration(seconds: secs),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsStorageService.init();
    await SettingsStorageService.safePrefs.clear();
    await LyricsService.init();
  });

  group('importFromString — definições', () {
    test('restaura cada tipo suportado e conta as chaves', () async {
      final r = await BackupService.importFromString(
        _backup({
          'constanza_theme_settings': '{"mode":"dark"}',
          'constanza_favorite_ids': ['1', '2'],
          'constanza_profile_name': 'Ana',
        }),
        const [],
      );
      final prefs = SettingsStorageService.safePrefs;
      expect(r!.settings, 3);
      expect(prefs.getString('constanza_theme_settings'), '{"mode":"dark"}');
      expect(prefs.getStringList('constanza_favorite_ids'), ['1', '2']);
      expect(prefs.getString('constanza_profile_name'), 'Ana');
    });

    test('inclui as chaves novas (estilo de letras, grelha, tutoriais)', () {
      for (final k in [
        'lyrics_effect_v1',
        'constanza_album_columns',
        'constanza_song_edits_v1',
        'constanza_tutorials_seen',
        'constanza_moments',
      ]) {
        expect(BackupService.exportedKeys, contains(k));
      }
    });

    test('ignora chaves fora da lista exportável', () async {
      final r = await BackupService.importFromString(
        _backup({'chave_estranha': 'x', 'constanza_profile_name': 'Ana'}),
        const [],
      );
      expect(r!.settings, 1);
      expect(
        SettingsStorageService.safePrefs.containsKey('chave_estranha'),
        isFalse,
      );
    });

    test('é aditivo: não apaga chaves ausentes do backup', () async {
      await SettingsStorageService.safePrefs.setString(
        'constanza_audio_settings',
        'existente',
      );
      await BackupService.importFromString(
        _backup({'constanza_profile_name': 'Ana'}),
        const [],
      );
      expect(
        SettingsStorageService.safePrefs.getString('constanza_audio_settings'),
        'existente',
      );
    });

    test('rejeita JSON inválido, formato futuro ou estrutura errada', () async {
      Future<Object?> imp(String s) =>
          BackupService.importFromString(s, const []);
      expect(await imp('não é json'), isNull);
      expect(await imp('[]'), isNull);
      expect(await imp(_backup({}, format: 3)), isNull);
      expect(await imp(_backup({}, format: '1')), isNull);
      expect(await imp(jsonEncode({'data': {}})), isNull);
    });

    test('aceita ficheiros v1 e v2', () async {
      expect(
        await BackupService.importFromString(_backup({}), const []),
        isNotNull,
      );
      expect(
        await BackupService.importFromString(_backup({}, format: 2), const []),
        isNotNull,
      );
    });
  });

  group('importFromString — letras', () {
    final lines = [
      const LyricLine(timestamp: Duration(seconds: 3), text: 'Primeira'),
      const LyricLine(text: 'Segunda'),
    ];
    Map<String, dynamic> entry(String id, String title, String artist) => {
      'id': id,
      'title': title,
      'artist': artist,
      'ms': 200000,
      'lines': lines.map((l) => l.toJson()).toList(),
      'offset': 250,
    };

    test(
      'reassocia pelo título/artista quando o ID é de outra música',
      () async {
        // No aparelho novo, o ID 7 é outra faixa; a certa é a 42.
        final songs = [
          _song('7', 'Outra Coisa', 'Alguém'),
          _song('42', 'Volto Sempre', 'Banda X'),
        ];
        final r = await BackupService.importFromString(
          _backup(
            {},
            format: 2,
            lyrics: [entry('7', 'Volto sempre!', 'banda x')],
          ),
          songs,
        );
        expect(r!.lyrics, 1);
        expect(r.lyricsUnmatched, 0);
        expect(LyricsService.load('42'), lines);
        expect(LyricsService.loadOffsetMs('42'), 250);
        expect(LyricsService.load('7'), isEmpty);
      },
    );

    test('conta as letras cuja música não existe neste aparelho', () async {
      final r = await BackupService.importFromString(
        _backup({}, format: 2, lyrics: [entry('1', 'Inexistente', 'Ninguém')]),
        [_song('1', 'Outra', 'Outro')],
      );
      expect(r!.lyrics, 0);
      expect(r.lyricsUnmatched, 1);
    });

    test('mesmo aparelho: mantém o ID original', () async {
      final r = await BackupService.importFromString(
        _backup({}, format: 2, lyrics: [entry('5', 'Canção', 'Artista')]),
        [_song('5', 'Canção', 'Artista')],
      );
      expect(r!.lyrics, 1);
      expect(LyricsService.load('5'), lines);
    });
  });

  group('SongMatcher e momentos', () {
    test('com várias versões escolhe a de duração mais próxima', () {
      final m = SongMatcher([
        _song('1', 'Tema', 'A', secs: 180),
        _song('2', 'Tema', 'A', secs: 245),
      ]);
      expect(
        m.resolve(id: '99', title: 'Tema', artist: 'A', durationMs: 240000),
        '2',
      );
    });

    test('sem biblioteca carregada confia no ID original', () {
      expect(
        SongMatcher(const []).resolve(id: '3', title: 'X', artist: 'Y'),
        '3',
      );
    });

    test('momentos apontam para a música certa após restauro', () {
      final raw = jsonEncode([
        {
          'id': 'm1',
          'songId': '7',
          'title': 'Volto Sempre',
          'artist': 'Banda X',
          'text': 'linha',
          'at': 0,
        },
      ]);
      final out = BackupService.remapMoments(
        raw,
        SongMatcher([
          _song('7', 'Outra', 'Alguém'),
          _song('42', 'Volto Sempre', 'Banda X'),
        ]),
      );
      expect((jsonDecode(out) as List).first['songId'], '42');
    });
  });
}
