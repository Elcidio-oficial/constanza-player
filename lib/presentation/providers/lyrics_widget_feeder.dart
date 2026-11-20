import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/presentation/providers/lyrics_provider.dart';
import 'package:constanza_player/presentation/providers/player_provider.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/widget_service.dart';

/// Alimenta o widget Letra do ecrã inicial, esteja o utilizador onde
/// estiver (e com o app em segundo plano enquanto a música toca).
///
/// Lê a letra guardada da faixa atual (não depende da tela de letras estar
/// aberta), respeita o ajuste de sincronização da música e só fala com o
/// Android quando a LINHA muda — não a cada atualização de posição.
class LyricsWidgetFeeder {
  LyricsWidgetFeeder(this._ref);

  final Ref _ref;
  String? _songId;
  List<LyricLine> _lines = const [];
  int _offsetMs = 0;
  int _lastIdx = -2;

  Future<void> _load(String? songId) async {
    _songId = songId;
    _lastIdx = -2;
    if (songId == null) {
      _lines = const [];
      _send(-1);
      return;
    }
    await LyricsService.init();
    if (_songId != songId) return;
    _lines = LyricsService.load(songId).where((l) => !l.isEmpty).toList();
    _offsetMs = LyricsService.loadOffsetMs(songId);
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

  void _send(int idx) {
    if (idx == _lastIdx) return;
    _lastIdx = idx;
    String at(int i) => i >= 0 && i < _lines.length ? _lines[i].text : '';
    if (_lines.isEmpty) {
      WidgetService.updateLyric(prev: '', cur: '', next: '');
    } else if (idx < 0) {
      // Antes da primeira linha (introdução): mostra o que vem aí.
      WidgetService.updateLyric(prev: '', cur: '♪', next: at(0));
    } else {
      WidgetService.updateLyric(
        prev: at(idx - 1),
        cur: at(idx),
        next: at(idx + 1),
      );
    }
  }
}

/// Mantido vivo pela raiz do app (ConstanzaApp). Só Android tem o widget.
final lyricsWidgetFeederProvider = Provider<LyricsWidgetFeeder?>((ref) {
  if (!Platform.isAndroid) return null;
  final f = LyricsWidgetFeeder(ref);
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
