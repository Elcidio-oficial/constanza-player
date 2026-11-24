import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/lyrics_translation_service.dart';
import 'package:constanza_player/services/settings_storage_service.dart';

/// Resultado de um restauro.
@immutable
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.settings,
    required this.lyrics,
    required this.lyricsUnmatched,
    this.translations = 0,
  });

  /// Traduções de letras gravadas.
  final int translations;

  /// Chaves de definições/dados restauradas.
  final int settings;

  /// Letras gravadas (já associadas a músicas deste aparelho).
  final int lyrics;

  /// Letras cuja música não foi encontrada neste aparelho.
  final int lyricsUnmatched;

  int get total => settings + lyrics;
}

/// Backup/restauro dos dados do utilizador num ficheiro JSON portátil,
/// independente do Auto Backup do Android e da conta Google.
///
/// Formato v2: `meta`, `data` (chaves do SharedPreferences) e `lyrics`
/// (letras com título/artista/duração, para as reassociar noutro aparelho,
/// onde os IDs do MediaStore são outros). Lê também ficheiros v1.
///
/// `translations` (traduções feitas pelo utilizador) é um campo aditivo do
/// v2, e não um v3, de propósito: versões antigas da app ignoram chaves
/// que não conhecem e continuam a abrir o backup (só sem as traduções).
class BackupService {
  BackupService._();

  static const _formatVersion = 2;

  @visibleForTesting
  static int get formatVersion => _formatVersion;

  /// Chaves do SharedPreferences que entram no backup. Caches (biblioteca,
  /// análise de áudio, BPM), estado de reprodução e credenciais não entram.
  @visibleForTesting
  static const exportedKeys = [
    // Aparência, áudio (inclui equalizador e efeitos) e biblioteca
    'constanza_theme_settings',
    'constanza_audio_settings',
    'constanza_library_settings',
    'constanza_album_shape',
    'constanza_album_columns',
    'constanza_artist_shape',
    'constanza_artist_columns',
    // Coleção
    'constanza_favorite_ids',
    'constanza_recent_searches',
    'constanza_music_folders',
    'constanza_user_playlists',
    'constanza_excluded_songs',
    'constanza_song_edits_v1',
    // Histórico, estatísticas, Retrospetiva e Momentos
    'constanza_play_history',
    'constanza_play_counts',
    'constanza_listening_months',
    'constanza_moments',
    // Perfil
    'constanza_profile_name',
    'constanza_profile_photo',
    // Estilo e sincronização das letras
    'lyrics_motion_v1',
    'lyrics_effect_v1',
    'lyrics_color_mode_v1',
    'lyrics_color_v1',
    'lyrics_gaps_v1',
    'lyrics_backdrop_v1',
    'lyrics_ground_v1',
    'lyrics_ground_preset_v1',
    'lyrics_ground_a_v1',
    'lyrics_ground_b_v1',
    'lyrics_tap_latency_v1',
    // Como a tradução aparece (as traduções vão no campo `translations`)
    LyricsTranslationService.modeKey,
    // Letra flutuante
    'floating_lyrics_enabled_v1',
    'floating_lyrics_opacity_v1',
    // Estilo dos botões de reprodução
    'constanza_control_style',
    // Tutoriais já vistos
    'constanza_tutorials_seen',
  ];

  // ── Exportar ───────────────────────────────────────────────

  static List<Map<String, dynamic>> _lyricsPayload(List<Song> songs) {
    final byId = {for (final s in songs) s.id: s};
    final out = <Map<String, dynamic>>[];
    for (final id in LyricsService.allSongIds()) {
      final lines = LyricsService.load(id);
      if (lines.isEmpty) continue;
      final s = byId[id];
      out.add({
        'id': id,
        if (s != null) 'title': s.title,
        if (s != null) 'artist': s.artist,
        if (s != null) 'ms': s.duration.inMilliseconds,
        'lines': lines.map((l) => l.toJson()).toList(),
        if (LyricsService.loadOffsetMs(id) != 0)
          'offset': LyricsService.loadOffsetMs(id),
      });
    }
    return out;
  }

  static Map<String, dynamic> _buildPayload(
    List<Song> songs, {
    required bool lyricsOnly,
  }) {
    final prefs = SettingsStorageService.safePrefs;
    final data = <String, dynamic>{};
    if (!lyricsOnly) {
      for (final key in exportedKeys) {
        final value = prefs.get(key);
        if (value != null) data[key] = value;
      }
    }
    return {
      'meta': {
        'format': _formatVersion,
        'kind': lyricsOnly ? 'lyrics' : 'full',
        'createdAt': DateTime.now().toIso8601String(),
        'app': 'Constanza Músicas',
      },
      'data': data,
      'lyrics': _lyricsPayload(songs),
      'translations': translationsPayload(songs),
    };
  }

  /// Traduções com título/artista/duração, como as letras.
  @visibleForTesting
  static List<Map<String, dynamic>> translationsPayload(List<Song> songs) {
    final byId = {for (final s in songs) s.id: s};
    return [
      for (final id in LyricsTranslationService.allSongIds())
        if (LyricsTranslationService.load(id) case final t?)
          {
            'id': id,
            if (byId[id] case final s?) ...{
              'title': s.title,
              'artist': s.artist,
              'ms': s.duration.inMilliseconds,
            },
            ...t.toJson(),
          },
    ];
  }

  /// Quantas letras guardadas existem (para mostrar no ecrã de backup).
  static int lyricsCount() => LyricsService.allSongIds().length;

  /// Exporta tudo (definições, coleção, momentos, estatísticas e letras).
  static Future<bool> exportAndShare(List<Song> songs) =>
      _export(songs, lyricsOnly: false);

  /// Exporta só as letras (com sincronização e ajustes).
  static Future<bool> exportLyricsAndShare(List<Song> songs) =>
      _export(songs, lyricsOnly: true);

  static Future<bool> _export(
    List<Song> songs, {
    required bool lyricsOnly,
  }) async {
    try {
      final payload = _buildPayload(songs, lyricsOnly: lyricsOnly);
      final json = jsonEncode(payload);
      final tmp = await getTemporaryDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final name = lyricsOnly ? 'constanza-letras' : 'constanza-backup';
      final file = File('${tmp.path}/$name-$stamp.json');
      await file.writeAsString(json, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          text: lyricsOnly
              ? 'Letras Constanza Músicas — $stamp'
              : 'Backup Constanza Músicas — $stamp',
        ),
      );
      return true;
    } catch (e) {
      debugPrint('[BackupService] export failed: $e');
      return false;
    }
  }

  // ── Importar ───────────────────────────────────────────────

  /// Restaura a partir do JSON. Devolve null se o formato é inválido.
  ///
  /// Restauro aditivo por chave: o que não vem no ficheiro fica como está.
  /// [songs] é a biblioteca deste aparelho, usada para reassociar letras e
  /// momentos às músicas certas.
  static Future<BackupRestoreResult?> importFromString(
    String jsonString,
    List<Song> songs,
  ) async {
    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is! Map<String, dynamic>) return null;
      final meta = decoded['meta'];
      final data = decoded['data'];
      if (meta is! Map || data is! Map) return null;
      final format = meta['format'];
      if (format is! int || format > _formatVersion) return null;

      final matcher = SongMatcher(songs);
      final prefs = SettingsStorageService.safePrefs;
      var restored = 0;
      for (final entry in data.entries) {
        final key = entry.key as String;
        if (!exportedKeys.contains(key)) continue;
        var value = entry.value;
        if (key == 'constanza_moments' && value is String) {
          value = remapMoments(value, matcher);
        }
        if (value is String) {
          await prefs.setString(key, value);
        } else if (value is bool) {
          await prefs.setBool(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is List) {
          await prefs.setStringList(
            key,
            value.map((e) => e.toString()).toList(),
          );
        } else {
          continue;
        }
        restored++;
      }

      var lyrics = 0;
      var unmatched = 0;
      final list = decoded['lyrics'];
      if (list is List) {
        for (final raw in list.whereType<Map>()) {
          final id = matcher.resolve(
            id: raw['id']?.toString(),
            title: raw['title'] as String?,
            artist: raw['artist'] as String?,
            durationMs: raw['ms'] as int?,
          );
          if (id == null) {
            unmatched++;
            continue;
          }
          final lines = (raw['lines'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => LyricLine.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          if (lines.isEmpty) continue;
          await LyricsService.save(id, lines);
          final offset = raw['offset'];
          if (offset is int) await LyricsService.saveOffsetMs(id, offset);
          lyrics++;
        }
      }
      var translations = 0;
      final trList = decoded['translations'];
      if (trList is List) {
        for (final raw in trList.whereType<Map>()) {
          final id = matcher.resolve(
            id: raw['id']?.toString(),
            title: raw['title'] as String?,
            artist: raw['artist'] as String?,
            durationMs: raw['ms'] as int?,
          );
          final t = LyricsTranslation.fromJson(raw);
          if (id == null || t == null || t.isEmpty) continue;
          await LyricsTranslationService.save(id, t);
          translations++;
        }
      }
      return BackupRestoreResult(
        settings: restored,
        lyrics: lyrics,
        lyricsUnmatched: unmatched,
        translations: translations,
      );
    } catch (e) {
      debugPrint('[BackupService] import failed: $e');
      return null;
    }
  }

  /// Aponta cada momento para o ID da música neste aparelho.
  @visibleForTesting
  static String remapMoments(String raw, SongMatcher matcher) {
    try {
      final list = (jsonDecode(raw) as List).whereType<Map>().map((m) {
        final copy = Map<String, dynamic>.from(m);
        final id = matcher.resolve(
          id: copy['songId']?.toString(),
          title: copy['title'] as String?,
          artist: copy['artist'] as String?,
        );
        if (id != null) copy['songId'] = id;
        return copy;
      }).toList();
      return jsonEncode(list);
    } catch (_) {
      return raw;
    }
  }
}

/// Encontra a música deste aparelho que corresponde a uma do backup.
///
/// O ID do MediaStore só serve se for a mesma música (mesmo título); noutro
/// aparelho o mesmo número aponta para outra faixa. Depois tenta
/// título+artista e, com várias versões, a de duração mais próxima.
@visibleForTesting
class SongMatcher {
  SongMatcher(List<Song> songs)
    : _byId = {for (final s in songs) s.id: s},
      _byKey = _group(songs);

  final Map<String, Song> _byId;
  final Map<String, List<Song>> _byKey;

  static String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  static String _key(String title, String artist) =>
      '${_norm(title)}|${_norm(artist)}';

  static Map<String, List<Song>> _group(List<Song> songs) {
    final m = <String, List<Song>>{};
    for (final s in songs) {
      (m[_key(s.title, s.artist)] ??= []).add(s);
    }
    return m;
  }

  /// ID local, ou null se a música não está neste aparelho. Sem biblioteca
  /// carregada ou sem título no backup (v1), confia no ID original.
  String? resolve({
    String? id,
    String? title,
    String? artist,
    int? durationMs,
  }) {
    if (title == null || title.isEmpty || _byId.isEmpty) return id;
    final same = id == null ? null : _byId[id];
    if (same != null && _norm(same.title) == _norm(title)) return id;
    final candidates = _byKey[_key(title, artist ?? '')];
    if (candidates == null || candidates.isEmpty) return null;
    if (durationMs == null || candidates.length == 1) {
      return candidates.first.id;
    }
    candidates.sort(
      (a, b) => (a.duration.inMilliseconds - durationMs).abs().compareTo(
        (b.duration.inMilliseconds - durationMs).abs(),
      ),
    );
    return candidates.first.id;
  }
}
