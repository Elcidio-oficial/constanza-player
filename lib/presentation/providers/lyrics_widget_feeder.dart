import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/presentation/providers/lyrics_provider.dart';
import 'package:constanza_player/presentation/providers/player_provider.dart';
import 'package:constanza_player/services/floating_lyrics_service.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/lyrics_translation_service.dart';
import 'package:constanza_player/services/widget_service.dart';

/// Alimenta o widget Letra do ecrã inicial e a letra flutuante, esteja o
/// utilizador onde estiver (e com o app em segundo plano enquanto a música
/// toca).
///
/// Lê a letra guardada da faixa atual (não depende da tela de letras estar
/// aberta), respeita o ajuste de sincronização da música e só fala com o
/// Android quando a LINHA muda — não a cada atualização de posição.
class LyricsWidgetFeeder {
  LyricsWidgetFeeder(
    this._ref, {
    this.pushToWidget = true,
    String Function()? titleOf,
  }) : _titleOf = titleOf;

  final Ref _ref;

  /// false nos testes (o widget do ecrã inicial é um canal nativo).
  final bool pushToWidget;

  /// Título da música atual (injetável nos testes, sem o player real).
  final String Function()? _titleOf;

  String? _songId;
  List<LyricLine> _lines = const [];
  List<String?>? _tr;
  int _offsetMs = 0;
  int _lastIdx = -2;

  /// Linha atual (+ seguinte e traduções) — a letra flutuante ouve isto.
  final frame = ValueNotifier<LyricsFrame>(const LyricsFrame());

  String get _title =>
      _titleOf?.call() ?? _ref.read(playerProvider).currentSong?.title ?? '';

  Future<void> _load(String? songId) async {
    _songId = songId;
    _lastIdx = -2;
    if (songId == null) {
      _lines = const [];
      _tr = null;
      _send(-1);
      return;
    }
    await LyricsService.init();
    await LyricsTranslationService.init();
    if (_songId != songId) return;
    _lines = LyricsService.load(songId).where((l) => !l.isEmpty).toList();
    _offsetMs = LyricsService.loadOffsetMs(songId);
    _loadTranslation();
    _tick(_ref.read(playerProvider).position);
  }

  void _loadTranslation() {
    final id = _songId;
    _tr = id == null
        ? null
        : LyricsTranslationService.load(
            id,
          )?.alignTo([for (final l in _lines) l.text]);
  }

  /// Tradução guardada/apagada: reenviar a linha atual com o novo texto.
  void _onTranslationChanged() {
    _loadTranslation();
    _lastIdx = -2;
    _tick(_ref.read(playerProvider).position);
  }

  void _tick(Duration pos) {
    if (_lines.isEmpty || !_lines.any((l) => l.isSynced)) {
      _send(-1);
      return;
    }
    final t = pos.inMilliseconds + _offsetMs;
    var idx = -1;
    for (var i = 0; i < _lines.length; i++) {
      final ts = _lines[i].timestamp;
      if (ts != null && ts.inMilliseconds <= t) idx = i;
    }
    _send(idx);
  }

  @visibleForTesting
  void debugLoad(List<LyricLine> lines, {List<String?>? translations}) {
    _songId = 'test';
    _lines = lines;
    _tr = translations;
    _lastIdx = -2;
  }

  @visibleForTesting
  void debugTick(Duration pos) => _tick(pos);

  /// Linhas extra para a letra flutuante (o cartão corta o que não cabe).
  static const _extraBefore = 2;
  static const _extraAfter = 10;

  void _send(int idx) {
    if (idx == _lastIdx) return;
    _lastIdx = idx;
    String at(int i) => i >= 0 && i < _lines.length ? _lines[i].text : '';
    String? trAt(int i) {
      final t = _tr;
      return t != null && i >= 0 && i < t.length ? t[i] : null;
    }

    List<String> range(int from, int to) => [
      for (var i = from < 0 ? 0 : from; i < to && i < _lines.length; i++)
        _lines[i].text,
    ];

    final synced = _lines.any((l) => l.isSynced);
    if (_lines.isEmpty) {
      if (pushToWidget) WidgetService.updateLyric(prev: '', cur: '', next: '');
      frame.value = LyricsFrame(title: _title);
    } else if (idx < 0) {
      // Antes da primeira linha (introdução): mostra o que vem aí.
      if (pushToWidget) {
        WidgetService.updateLyric(prev: '', cur: '♪', next: at(0));
      }
      frame.value = LyricsFrame(
        current: synced ? '♪' : '',
        next: synced ? at(0) : '',
        nextTr: synced ? trAt(0) : null,
        title: _title,
        after: synced ? range(1, 1 + _extraAfter) : const [],
      );
    } else {
      if (pushToWidget) {
        WidgetService.updateLyric(
          prev: at(idx - 1),
          cur: at(idx),
          next: at(idx + 1),
        );
      }
      frame.value = LyricsFrame(
        current: at(idx),
        next: at(idx + 1),
        currentTr: trAt(idx),
        nextTr: trAt(idx + 1),
        title: _title,
        before: range(idx - _extraBefore, idx),
        after: range(idx + 2, idx + 2 + _extraAfter),
      );
    }
  }

  void dispose() {
    LyricsTranslationService.revision.removeListener(_onTranslationChanged);
    frame.dispose();
  }
}

/// Mantido vivo pela raiz do app (ConstanzaApp). Só Android tem o widget e
/// a letra flutuante.
final lyricsWidgetFeederProvider = Provider<LyricsWidgetFeeder?>((ref) {
  if (!Platform.isAndroid) return null;
  final f = LyricsWidgetFeeder(ref);
  LyricsTranslationService.revision.addListener(f._onTranslationChanged);
  ref.onDispose(f.dispose);
  ref.listen<String?>(playerProvider.select((s) => s.currentSong?.id), (
    prev,
    next,
  ) {
    if (next != prev) f._load(next);
  }, fireImmediately: true);
  ref.listen<Duration>(
    playerProvider.select((s) => s.position),
    (_, pos) => f._tick(pos),
  );
  // Letra nova (busca online, Estúdio, ajuste) para a faixa atual: recarrega.
  ref.listen<LyricsState>(lyricsProvider, (prev, next) {
    if (next.songId != null &&
        next.songId == f._songId &&
        (prev?.lines != next.lines || prev?.offsetMs != next.offsetMs)) {
      f._load(next.songId);
    }
  });
  return f;
});
