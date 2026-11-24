import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uma linha traduzida: o texto original (para reencontrar a linha mesmo
/// que a letra seja editada depois) e a tradução.
@immutable
class TranslatedLine {
  const TranslatedLine(this.original, this.text);
  final String original;
  final String text;

  Map<String, dynamic> toJson() => {'o': original, 't': text};

  static TranslatedLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final o = raw['o'], t = raw['t'];
    if (o is! String || t is! String) return null;
    return TranslatedLine(o, t);
  }

  @override
  bool operator ==(Object other) =>
      other is TranslatedLine &&
      other.original == original &&
      other.text == text;

  @override
  int get hashCode => Object.hash(original, text);
}

/// Tradução de uma letra, feita pelo utilizador, num idioma.
@immutable
class LyricsTranslation {
  const LyricsTranslation({required this.lang, required this.lines});

  /// Código do idioma (ex.: `pt`, `en`, `es`) ou nome livre.
  final String lang;
  final List<TranslatedLine> lines;

  bool get isEmpty => lines.every((l) => l.text.trim().isEmpty);

  Map<String, dynamic> toJson() => {
    'lang': lang,
    'lines': [
      for (final l in lines)
        if (l.text.trim().isNotEmpty) l.toJson(),
    ],
  };

  static LyricsTranslation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final lang = raw['lang'];
    final list = raw['lines'];
    if (lang is! String || list is! List) return null;
    final lines = list.map(TranslatedLine.fromJson).whereType<TranslatedLine>();
    return LyricsTranslation(lang: lang, lines: lines.toList());
  }

  /// Tradução de cada linha de [original], pela mesma ordem (`null` = sem
  /// tradução). Ver [LyricsTranslationService.align].
  List<String?> alignTo(List<String> original) =>
      LyricsTranslationService.align(original, lines);
}

/// Como a tradução aparece no ecrã de letras. O nome é guardado.
enum TranslationMode {
  /// Só a letra original.
  off,

  /// Original com a tradução por baixo de cada linha.
  both,

  /// Só a tradução (a original onde a linha não foi traduzida).
  only,
}

/// Traduções de letras feitas pelos utilizadores, guardadas no aparelho
/// (SharedPreferences, `lyrics_tr_v1_{songId}`) e incluídas no backup.
class LyricsTranslationService {
  LyricsTranslationService._();

  static const _prefix = 'lyrics_tr_v1_';
  static const modeKey = 'lyrics_tr_mode_v1';
  static SharedPreferences? _prefs;

  /// Sobe a cada tradução guardada/apagada — quem mostra traduções fora do
  /// ecrã de letras (letra flutuante) ouve isto para recarregar.
  static final revision = ValueNotifier<int>(0);

  static Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  @visibleForTesting
  static void resetForTest() => _prefs = null;

  static LyricsTranslation? load(String songId) {
    final raw = _prefs?.getString('$_prefix$songId');
    if (raw == null) return null;
    try {
      final t = LyricsTranslation.fromJson(jsonDecode(raw));
      return (t == null || t.isEmpty) ? null : t;
    } catch (_) {
      return null;
    }
  }

  /// Guarda; uma tradução vazia apaga a anterior (não fica lixo no backup).
  static Future<void> save(String songId, LyricsTranslation t) async {
    if (t.isEmpty) return delete(songId);
    await _prefs?.setString('$_prefix$songId', jsonEncode(t.toJson()));
    revision.value++;
  }

  static Future<void> delete(String songId) async {
    await _prefs?.remove('$_prefix$songId');
    revision.value++;
  }

  static List<String> allSongIds() => [
    for (final k in _prefs?.getKeys() ?? const <String>{})
      if (k.startsWith(_prefix)) k.substring(_prefix.length),
  ];

  static TranslationMode loadMode() {
    final name = _prefs?.getString(modeKey);
    return TranslationMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => TranslationMode.both,
    );
  }

  static Future<void> saveMode(TranslationMode m) async {
    await _prefs?.setString(modeKey, m.name);
  }

  /// Texto comparável: sem espaços a mais nem maiúsculas.
  static String normalize(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  /// Encaixa as linhas traduzidas na letra [original] pelo texto, não pelo
  /// índice — se a letra for editada (linhas inseridas, apagadas ou
  /// reordenadas), cada tradução continua na sua linha.
  ///
  /// Linhas repetidas consomem as traduções pela ordem em que foram
  /// guardadas; esgotadas, reutilizam a última (um refrão traduzido uma
  /// vez fica traduzido em todas as repetições).
  static List<String?> align(
    List<String> original,
    List<TranslatedLine> lines,
  ) {
    final queues = <String, List<String>>{};
    for (final l in lines) {
      if (l.text.trim().isEmpty) continue;
      queues.putIfAbsent(normalize(l.original), () => []).add(l.text.trim());
    }
    final used = <String, int>{};
    return [
      for (final o in original)
        () {
          final key = normalize(o);
          final q = queues[key];
          if (q == null || q.isEmpty) return null;
          final n = used[key] ?? 0;
          used[key] = n + 1;
          return q[n < q.length ? n : q.length - 1];
        }(),
    ];
  }
}
