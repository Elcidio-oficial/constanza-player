import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/presentation/providers/lyrics_provider.dart';
import 'package:constanza_player/presentation/providers/player_provider.dart';
import 'package:constanza_player/services/lyrics_fetch_service.dart';
import 'package:constanza_player/services/lyrics_service.dart';

/// Procura a letra assim que uma música começa a tocar, esteja o utilizador
/// onde estiver — ao abrir a tela de letras ela já está lá.
///
/// - só procura se não houver letra guardada nem marca de "sem letra";
/// - espera 1,5 s na faixa (saltar músicas rapidamente não gera pedidos);
/// - uma busca de cada vez e nunca a mesma música duas vezes na sessão;
/// - falha de rede NÃO marca "sem letra" (tenta de novo noutra reprodução);
/// - o resultado vai sempre para a música certa (applyOnlineResult tem o
///   guard de corrida).
class LyricsPrefetcher {
  LyricsPrefetcher(this._ref);

  final Ref _ref;
  Timer? _debounce;
  bool _busy = false;
  final _tried = <String>{};

  void onSongChanged(Song? song) {
    _debounce?.cancel();
    if (song == null || _tried.contains(song.id)) return;
    _debounce = Timer(const Duration(milliseconds: 1500), () => _run(song));
  }

  Future<void> _run(Song song) async {
    if (_busy) return;
    // Ainda é a mesma faixa?
    if (_ref.read(playerProvider).currentSong?.id != song.id) return;
    await LyricsService.init();
    if (LyricsService.load(song.id).isNotEmpty ||
        LyricsService.isMarkedMissing(song.id)) {
      _tried.add(song.id);
      return;
    }
    _busy = true;
    _tried.add(song.id);
    try {
      final lines = await LyricsFetchService.fetch(
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
      );
      final notifier = _ref.read(lyricsProvider.notifier);
      if (lines != null && lines.isNotEmpty) {
        await notifier.applyOnlineResult(song.id, lines);
      } else {
        await notifier.markOnlineMissFor(song.id);
      }
    } on LyricsNetworkException {
      _tried.remove(song.id); // sem rede: volta a tentar mais tarde
    } catch (_) {
      // Erro inesperado: silencioso em segundo plano (a tela de letras
      // continua a permitir a busca manual).
    } finally {
      _busy = false;
    }
  }

  void dispose() => _debounce?.cancel();
}

/// Mantido vivo pela raiz do app (ConstanzaApp).
final lyricsPrefetchProvider = Provider<LyricsPrefetcher>((ref) {
  final p = LyricsPrefetcher(ref);
  ref.listen<Song?>(
    playerProvider.select((s) => s.currentSong),
    (prev, next) {
      if (next?.id != prev?.id) p.onSongChanged(next);
    },
    fireImmediately: true,
  );
  ref.onDispose(p.dispose);
  return p;
});
