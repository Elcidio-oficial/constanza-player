import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/services/settings_storage_service.dart';

/// Uma linha de letra guardada pelo utilizador ("Momento").
///
/// Guarda título e artista à parte para a página continuar legível mesmo
/// que a música saia da biblioteca.
@immutable
class Moment {
  const Moment({
    required this.id,
    required this.songId,
    required this.title,
    required this.artist,
    required this.text,
    required this.position,
    required this.savedAt,
    this.name,
  });

  /// Nome dado pelo utilizador ("O nosso casamento"); null = sem nome.
  final String? name;

  bool get hasName => name != null && name!.trim().isNotEmpty;

  Moment copyWith({String? Function()? name}) => Moment(
    id: id,
    songId: songId,
    title: title,
    artist: artist,
    text: text,
    position: position,
    savedAt: savedAt,
    name: name == null ? this.name : name(),
  );

  final String id;
  final String songId;
  final String title;
  final String artist;
  final String text;

  /// Ponto da música onde a linha começa (null em letras sem tempos).
  final Duration? position;
  final DateTime savedAt;

  int get numericSongId => int.tryParse(songId) ?? 0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'songId': songId,
    'title': title,
    'artist': artist,
    'text': text,
    'ms': position?.inMilliseconds,
    'at': savedAt.millisecondsSinceEpoch,
    if (hasName) 'name': name!.trim(),
  };

  factory Moment.fromJson(Map<String, dynamic> j) => Moment(
    id: j['id'] as String,
    songId: j['songId'] as String,
    title: j['title'] as String? ?? '',
    artist: j['artist'] as String? ?? '',
    text: j['text'] as String? ?? '',
    position: j['ms'] == null ? null : Duration(milliseconds: j['ms'] as int),
    savedAt: DateTime.fromMillisecondsSinceEpoch(j['at'] as int? ?? 0),
    name: j['name'] as String?,
  );
}

class MomentsNotifier extends StateNotifier<List<Moment>> {
  MomentsNotifier() : super(_load());

  static const _key = 'constanza_moments';

  static List<Moment> _load() {
    if (!SettingsStorageService.isInitialized) return const [];
    final raw = SettingsStorageService.safePrefs.getString(_key);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Moment.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('[Moments] load error: $e');
      return const [];
    }
  }

  Future<void> _persist() async {
    try {
      await SettingsStorageService.safePrefs.setString(
        _key,
        jsonEncode(state.map((m) => m.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('[Moments] persist error: $e');
    }
  }

  /// O momento já guardado para esta linha desta música, se houver.
  Moment? find(String songId, String text) {
    final t = text.trim();
    return state.where((m) => m.songId == songId && m.text == t).firstOrNull;
  }

  /// Guarda a linha (mais recente primeiro). Devolve o momento criado.
  Moment add(Song song, String text, Duration? position) {
    final existing = find(song.id, text);
    if (existing != null) return existing;
    final now = DateTime.now();
    // O relógio pode ter resolução grosseira: dois momentos seguidos
    // ficavam com o mesmo id (e apagar um apagava os dois).
    var id = '${song.id}_${now.microsecondsSinceEpoch}';
    for (var n = 1; state.any((x) => x.id == id); n++) {
      id = '${song.id}_${now.microsecondsSinceEpoch}_$n';
    }
    final m = Moment(
      id: id,
      songId: song.id,
      title: song.title,
      artist: song.artist,
      text: text.trim(),
      position: position,
      savedAt: now,
    );
    state = [m, ...state];
    _persist();
    return m;
  }

  void remove(String id) {
    state = state.where((m) => m.id != id).toList();
    _persist();
  }

  /// Dá (ou tira, com texto vazio) um nome ao momento.
  void rename(String id, String name) {
    final n = name.trim();
    state = [
      for (final m in state)
        m.id == id ? m.copyWith(name: () => n.isEmpty ? null : n) : m,
    ];
    _persist();
  }

  /// Apaga vários de uma vez; devolve-os com o índice original (desfazer).
  List<(Moment, int)> removeAll(Set<String> ids) {
    final removed = <(Moment, int)>[
      for (final (i, m) in state.indexed)
        if (ids.contains(m.id)) (m, i),
    ];
    state = state.where((m) => !ids.contains(m.id)).toList();
    _persist();
    return removed;
  }

  /// Repõe vários momentos apagados nas posições originais.
  void restoreAll(List<(Moment, int)> items) {
    final list = [...state];
    for (final (m, i) in items) {
      if (list.any((x) => x.id == m.id)) continue;
      list.insert(i.clamp(0, list.length), m);
    }
    state = list;
    _persist();
  }

  /// Substitui tudo (restauro de backup).
  void replaceAll(List<Moment> items) {
    state = items;
    _persist();
  }

  /// Relê do armazenamento (depois de restaurar um backup).
  void reload() => state = _load();

  /// Repõe um momento apagado (desfazer), na posição original.
  void restore(Moment m, int index) {
    if (state.any((x) => x.id == m.id)) return;
    final list = [...state];
    list.insert(index.clamp(0, list.length), m);
    state = list;
    _persist();
  }
}

final momentsProvider = StateNotifierProvider<MomentsNotifier, List<Moment>>(
  (ref) => MomentsNotifier(),
);
