import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:constanza_player/domain/entities/lyric_line.dart';

/// Serviço de persistência de letras de músicas.
///
/// Cada canção tem suas letras guardadas em SharedPreferences com a chave
/// `lyrics_v1_{songId}` como JSON array de linhas.
/// Suporta importação e exportação no formato LRC padrão.
class LyricsService {
  static const _prefix = 'lyrics_v1_';
  static const _missPrefix = 'lyrics_miss_v1_';
  static SharedPreferences? _prefs;

  static Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  // ── Marcador "sem letra online" ─────────────────────────────
  // Evita repetir a busca automática a cada abertura quando já se
  // confirmou que o LRCLIB não tem letra para esta música. O
  // utilizador ainda pode forçar nova busca ("Tentar novamente").

  static bool isMarkedMissing(String songId) =>
      _prefs?.getBool('$_missPrefix$songId') ?? false;

  static Future<void> markMissing(String songId) async {
    await _prefs?.setBool('$_missPrefix$songId', true);
  }

  static Future<void> clearMissing(String songId) async {
    await _prefs?.remove('$_missPrefix$songId');
  }

  // ── CRUD ───────────────────────────────────────────────────

  static List<LyricLine> load(String songId) {
    final raw = _prefs?.getString('$_prefix$songId');
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => LyricLine.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(String songId, List<LyricLine> lines) async {
    await _prefs?.setString(
      '$_prefix$songId',
      jsonEncode(lines.map((l) => l.toJson()).toList()),
    );
    // Há letra guardada → o marcador de "sem letra" deixa de fazer sentido.
    if (lines.isNotEmpty) await clearMissing(songId);
  }

  static Future<void> delete(String songId) async {
    await _prefs?.remove('$_prefix$songId');
  }

  /// IDs de todas as músicas com letra guardada (para o backup).
  static List<String> allSongIds() => [
    for (final k in _prefs?.getKeys() ?? const <String>{})
      if (k.startsWith(_prefix)) k.substring(_prefix.length),
  ];

  // ── Ajuste de sincronização (por música) ────────────────────
  // Positivo = a letra aparece mais cedo; negativo = mais tarde.

  static const _offsetPrefix = 'lyrics_offset_v1_';

  static int loadOffsetMs(String songId) =>
      _prefs?.getInt('$_offsetPrefix$songId') ?? 0;

  static Future<void> saveOffsetMs(String songId, int ms) async {
    if (ms == 0) {
      await _prefs?.remove('$_offsetPrefix$songId');
    } else {
      await _prefs?.setInt('$_offsetPrefix$songId', ms);
    }
  }

  // ── LRC Import/Export ───────────────────────────────────────

  static final _tagRegex = RegExp(r'\[(\d+):(\d+)(?:[.:](\d+))?\]');
  static final _wordTagRegex = RegExp(r'<\d+:\d+(?:[.:]\d+)?>');
  static final _offsetRegex = RegExp(
    r'^\[offset:\s*([+-]?\d+)\s*\]$',
    caseSensitive: false,
  );
  static final _metaRegex = RegExp(r'^\[[a-zA-Z#]+:.*\]$');

  /// Parseia texto no formato LRC e retorna lista de [LyricLine].
  ///
  /// Suporta `[m:ss.xx]`, `[m:ss.x]`, `[mm:ss]`, `[mm:ss:xx]`; várias marcas
  /// na mesma linha (`[00:12.00][00:45.00]refrão` → duas linhas); a tag
  /// `[offset:±ms]` (positivo = letra mais cedo, como no padrão LRC); e remove
  /// as marcas de palavra do LRC "enhanced" (`<00:12.34>`) do texto.
  static List<LyricLine> parseLrc(String lrc) {
    final lines = <LyricLine>[];
    var offsetMs = 0;

    for (final rawLine in lrc.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      final off = _offsetRegex.firstMatch(trimmed);
      if (off != null) {
        offsetMs = int.tryParse(off.group(1)!) ?? 0;
        continue;
      }

      // Marcas de tempo consecutivas no início da linha.
      final stamps = <int>[];
      var rest = trimmed;
      while (true) {
        final m = _tagRegex.matchAsPrefix(rest);
        if (m == null) break;
        final cs = m.group(3);
        stamps.add(
          (int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!)) * 1000 +
              (cs != null ? _centisToMs(cs) : 0),
        );
        rest = rest.substring(m.end).trimLeft();
      }

      if (stamps.isNotEmpty) {
        final text = rest
            .replaceAll(_wordTagRegex, '')
            .replaceAll(RegExp(r'\s{2,}'), ' ')
            .trim();
        if (text.isEmpty) continue;
        for (final ms in stamps) {
          lines.add(
            LyricLine(
              timestamp: Duration(milliseconds: ms),
              text: text,
            ),
          );
        }
      } else if (_metaRegex.hasMatch(trimmed)) {
        continue; // ignora tags LRC de metadados ([ar:], [ti:], [length:]…)
      } else if (!trimmed.startsWith('[')) {
        // Linha sem timestamp — adicionada como não sincronizada
        lines.add(LyricLine(text: trimmed));
      }
    }

    // [offset:] positivo adianta a letra: subtrai de todas as marcas.
    if (offsetMs != 0) {
      for (var i = 0; i < lines.length; i++) {
        final ts = lines[i].timestamp;
        if (ts == null) continue;
        final ms = ts.inMilliseconds - offsetMs;
        lines[i] = lines[i].copyWith(
          timestamp: Duration(milliseconds: ms < 0 ? 0 : ms),
        );
      }
    }

    // Ordena as sincronizadas por timestamp; o List.sort do Dart não é
    // estável, por isso o índice original desempata (e mantém as não
    // sincronizadas na ordem do ficheiro, no fim).
    final indexed = [for (var i = 0; i < lines.length; i++) (i, lines[i])];
    indexed.sort((a, b) {
      final ta = a.$2.timestamp, tb = b.$2.timestamp;
      if (ta != null && tb != null) {
        final c = ta.compareTo(tb);
        if (c != 0) return c;
      } else if (ta != null) {
        return -1;
      } else if (tb != null) {
        return 1;
      }
      return a.$1.compareTo(b.$1);
    });

    return [for (final e in indexed) e.$2];
  }

  /// Exporta a lista de linhas no formato LRC padrão.
  static String exportLrc(List<LyricLine> lines) {
    final buf = StringBuffer();
    for (final line in lines) {
      if (line.isSynced) {
        final m = line.timestamp!.inMinutes;
        final s = line.timestamp!.inSeconds.remainder(60);
        final cs = (line.timestamp!.inMilliseconds.remainder(1000) / 10)
            .round();
        buf.writeln(
          '[${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}]${line.text}',
        );
      } else {
        buf.writeln(line.text);
      }
    }
    return buf.toString().trimRight();
  }

  static int _centisToMs(String cs) {
    // Converte "xx", "x" ou "xxx" para millisegundos
    if (cs.length == 1) return int.parse(cs) * 100;
    if (cs.length == 2) return int.parse(cs) * 10;
    if (cs.length >= 3) return int.parse(cs.substring(0, 3));
    return 0;
  }
}
