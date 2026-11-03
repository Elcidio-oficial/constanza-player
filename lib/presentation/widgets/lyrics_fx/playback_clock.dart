import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Posição da música estimada a cada frame.
///
/// O player só publica a posição a cada ~100–200 ms. Para a letra (e
/// sobretudo para marcar tempos no estúdio) isso é grosso demais: este
/// relógio extrapola a partir da última leitura (× velocidade) e, quando chega
/// uma leitura nova, corrige — a meio caminho se a diferença for jitter (a
/// linha não pisca para trás), direto se for um seek.
class PlaybackClock extends ValueNotifier<Duration> {
  PlaybackClock(TickerProvider vsync, {Duration initial = Duration.zero})
    : _anchorPos = initial,
      super(initial) {
    _ticker = vsync.createTicker(_onTick)..start();
  }

  late final Ticker _ticker;
  Duration _anchorPos;
  Duration _anchorElapsed = Duration.zero;
  Duration _lastElapsed = Duration.zero;
  bool _playing = false;
  double _speed = 1.0;

  /// Estimativa máxima sem nova leitura do player (buffer, travamento).
  static const _maxExtrapolation = Duration(milliseconds: 1500);

  bool get playing => _playing;

  void report(Duration pos) {
    final diffMs = (pos - value).inMilliseconds;
    _anchorPos = diffMs.abs() < 250
        ? value + Duration(milliseconds: diffMs ~/ 2)
        : pos;
    _anchorElapsed = _lastElapsed;
    if (!_playing) value = _anchorPos;
  }

  /// Salto conhecido (seek feito por nós): sem suavização.
  void jump(Duration pos) {
    _anchorPos = pos;
    _anchorElapsed = _lastElapsed;
    value = pos;
  }

  set playing(bool v) {
    if (v == _playing) return;
    _anchorPos = value;
    _anchorElapsed = _lastElapsed;
    _playing = v;
  }

  set speed(double v) {
    _anchorPos = value;
    _anchorElapsed = _lastElapsed;
    _speed = v;
  }

  void _onTick(Duration elapsed) {
    _lastElapsed = elapsed;
    if (!_playing) return;
    var since = elapsed - _anchorElapsed;
    if (since > _maxExtrapolation) since = _maxExtrapolation;
    value = _anchorPos + since * _speed;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
