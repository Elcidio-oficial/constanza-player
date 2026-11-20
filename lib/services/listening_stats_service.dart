import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/settings_storage_service.dart';

/// Estatísticas de escuta agrupadas por mês, para a Retrospetiva.
///
/// O histórico de reprodução guarda só as últimas 500 entradas e não sabe
/// quanto tempo cada faixa tocou de facto; aqui fica um agregado compacto
/// por mês (contagens e milissegundos realmente ouvidos), que cabe no
/// SharedPreferences mesmo com anos de uso.
///
/// Formato: `{"2026-11": {"p": {id: plays}, "ms": {id: ms}, "s": {id: [título, artista]}}}`.
class ListeningStatsService {
  ListeningStatsService._();

  static const _key = 'constanza_listening_months';

  /// Meses guardados: o atual e os 12 anteriores.
  static const _keepMonths = 13;

  static Map<String, dynamic>? _cache;
  static int _pendingMs = 0;
  static Timer? _flushTimer;

  static Map<String, dynamic> get _data {
    if (_cache != null) return _cache!;
    final raw = SettingsStorageService.safePrefs.getString(_key);
    try {
      _cache = raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      _cache = {};
    }
    return _cache!;
  }

  static String monthKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  static Map<String, dynamic> _month(DateTime d) {
    final m =
        _data.putIfAbsent(monthKey(d), () => <String, dynamic>{})
            as Map<String, dynamic>;
    m.putIfAbsent('p', () => <String, dynamic>{});
    m.putIfAbsent('ms', () => <String, dynamic>{});
    m.putIfAbsent('s', () => <String, dynamic>{});
    return m;
  }

  static void _remember(Map<String, dynamic> month, Song song) {
    (month['s'] as Map<String, dynamic>)[song.id] = [song.title, song.artist];
  }

  /// Uma reprodução iniciada.
  static void recordPlay(Song song) {
    if (!SettingsStorageService.isInitialized) return;
    final m = _month(DateTime.now());
    final plays = m['p'] as Map<String, dynamic>;
    plays[song.id] = ((plays[song.id] as int?) ?? 0) + 1;
    _remember(m, song);
    _scheduleFlush(immediate: true);
  }

  /// Tempo efetivamente ouvido (chamado em pequenos incrementos pelo player).
  static void addListened(Song song, Duration d) {
    if (!SettingsStorageService.isInitialized || d <= Duration.zero) return;
    final m = _month(DateTime.now());
    final ms = m['ms'] as Map<String, dynamic>;
    ms[song.id] = ((ms[song.id] as int?) ?? 0) + d.inMilliseconds;
    _remember(m, song);
    _pendingMs += d.inMilliseconds;
    // Grava a cada ~30 s de escuta: o bastante para não perder quase nada se
    // o processo morrer, sem escrever no disco a cada atualização de posição.
    if (_pendingMs >= 30000) _scheduleFlush(immediate: true);
  }

  static void _scheduleFlush({bool immediate = false}) {
    _flushTimer?.cancel();
    _flushTimer = Timer(
      immediate ? const Duration(seconds: 2) : const Duration(seconds: 30),
      flush,
    );
  }

  static Future<void> flush() async {
    _flushTimer?.cancel();
    _pendingMs = 0;
    final data = _data;
    if (data.length > _keepMonths) {
      final keys = data.keys.toList()..sort();
      for (final k in keys.take(data.length - _keepMonths)) {
        data.remove(k);
      }
    }
    try {
      await SettingsStorageService.safePrefs.setString(_key, jsonEncode(data));
    } catch (e) {
      debugPrint('[ListeningStats] flush error: $e');
    }
  }

  /// Meses com dados, do mais recente para o mais antigo.
  static List<DateTime> availableMonths() {
    final keys = _data.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final k in keys)
        if (_parse(k) case final d?) d,
    ];
  }

  static DateTime? _parse(String key) {
    final parts = key.split('-');
    if (parts.length != 2) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    return (y == null || m == null) ? null : DateTime(y, m);
  }

  /// Retrospetiva de um mês, ou null se nesse mês não se ouviu nada.
  /// [withTopLine] false salta a frase do mês (lê as letras de até 60
  /// músicas) — para resumos rápidos como o cartão da Home.
  static MonthRecap? recap(DateTime month, {bool withTopLine = true}) {
    final raw = _data[monthKey(month)] as Map<String, dynamic>?;
    if (raw == null) return null;
    final plays = (raw['p'] as Map<String, dynamic>? ?? {}).map(
      (k, v) => MapEntry(k, v as int),
    );
    final ms = (raw['ms'] as Map<String, dynamic>? ?? {}).map(
      (k, v) => MapEntry(k, v as int),
    );
    final meta = raw['s'] as Map<String, dynamic>? ?? {};
    if (plays.isEmpty && ms.isEmpty) return null;

    String titleOf(String id) => (meta[id] as List?)?.first as String? ?? '';
    String artistOf(String id) => (meta[id] as List?)?.last as String? ?? '';

    final ids = {...plays.keys, ...ms.keys};
    final songs =
        [
          for (final id in ids)
            RecapSong(
              id: id,
              title: titleOf(id),
              artist: artistOf(id),
              plays: plays[id] ?? 0,
              listened: Duration(milliseconds: ms[id] ?? 0),
            ),
        ]..sort((a, b) {
          final c = b.plays.compareTo(a.plays);
          return c != 0 ? c : b.listened.compareTo(a.listened);
        });

    // Artistas pelo tempo ouvido (é o que melhor diz "quem ouviste mais").
    final byArtist = <String, RecapArtist>{};
    for (final s in songs) {
      final name = s.artist.trim();
      if (name.isEmpty) continue;
      final a = byArtist[name];
      byArtist[name] = RecapArtist(
        name: name,
        plays: (a?.plays ?? 0) + s.plays,
        listened: (a?.listened ?? Duration.zero) + s.listened,
        // Faixa mais tocada do artista: serve de capa no cartão.
        topSongId: a?.topSongId ?? s.id,
      );
    }
    final artists = byArtist.values.toList()
      ..sort((a, b) {
        final c = b.listened.compareTo(a.listened);
        return c != 0 ? c : b.plays.compareTo(a.plays);
      });

    return MonthRecap(
      month: DateTime(month.year, month.month),
      songs: songs,
      artists: artists,
      totalListened: songs.fold(Duration.zero, (t, s) => t + s.listened),
      totalPlays: songs.fold(0, (t, s) => t + s.plays),
      topLine: withTopLine ? _topLine(songs) : null,
    );
  }

  /// A frase de letra que mais se ouviu no mês: cada linha conta tantas
  /// vezes quantas a música tocou (e quantas vezes se repete nela, como
  /// um refrão). Só entram letras já guardadas no aparelho.
  static RecapLine? _topLine(List<RecapSong> songs) {
    final counts = <String, int>{};
    final original = <String, String>{};
    final source = <String, RecapSong>{};
    for (final s in songs.take(60)) {
      if (s.plays == 0) continue;
      for (final line in LyricsService.load(s.id)) {
        final text = line.text.trim();
        if (text.length < 8) continue;
        final norm = text.toLowerCase().replaceAll(
          RegExp(r'[^\p{L}\p{N} ]', unicode: true),
          '',
        );
        if (norm.trim().isEmpty) continue;
        counts[norm] = (counts[norm] ?? 0) + s.plays;
        original.putIfAbsent(norm, () => text);
        source.putIfAbsent(norm, () => s);
      }
    }
    if (counts.isEmpty) return null;
    final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
    return RecapLine(
      text: original[best.key]!,
      times: best.value,
      song: source[best.key]!,
    );
  }
}

class RecapSong {
  const RecapSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.plays,
    required this.listened,
  });
  final String id;
  final String title;
  final String artist;
  final int plays;
  final Duration listened;

  int get numericId => int.tryParse(id) ?? 0;
}

class RecapArtist {
  const RecapArtist({
    required this.name,
    required this.plays,
    required this.listened,
    required this.topSongId,
  });
  final String name;
  final int plays;
  final Duration listened;
  final String topSongId;

  int get topSongNumericId => int.tryParse(topSongId) ?? 0;
}

class RecapLine {
  const RecapLine({
    required this.text,
    required this.times,
    required this.song,
  });
  final String text;
  final int times;
  final RecapSong song;
}

class MonthRecap {
  const MonthRecap({
    required this.month,
    required this.songs,
    required this.artists,
    required this.totalListened,
    required this.totalPlays,
    required this.topLine,
  });
  final DateTime month;
  final List<RecapSong> songs;
  final List<RecapArtist> artists;
  final Duration totalListened;
  final int totalPlays;
  final RecapLine? topLine;
}
