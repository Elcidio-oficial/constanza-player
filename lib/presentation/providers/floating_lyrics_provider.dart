import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:constanza_player/presentation/providers/lyrics_widget_feeder.dart';
import 'package:constanza_player/services/floating_lyrics_service.dart';

@immutable
class FloatingLyricsState {
  const FloatingLyricsState({
    this.enabled = false,
    this.opacity = 0.85,
    this.blocked = false,
  });

  /// O utilizador ligou a letra flutuante.
  final bool enabled;

  /// Opacidade do cartão (0,3–1). O texto fica sempre opaco.
  final double opacity;

  /// O sistema recusou mostrar (sem permissão, ou MIUI a bloquear janelas
  /// em segundo plano) — a interface explica o que fazer.
  final bool blocked;

  FloatingLyricsState copyWith({
    bool? enabled,
    double? opacity,
    bool? blocked,
  }) => FloatingLyricsState(
    enabled: enabled ?? this.enabled,
    opacity: opacity ?? this.opacity,
    blocked: blocked ?? this.blocked,
  );
}

/// Letra flutuante por cima de outras apps.
///
/// Aparece só com a app fora de frente (com ela aberta, a letra já está no
/// ecrã) e recebe uma mensagem por LINHA — o feeder só emite quando a linha
/// muda, nada é enviado a cada frame.
class FloatingLyricsController extends StateNotifier<FloatingLyricsState> {
  FloatingLyricsController(this._bridge, this._frames)
    : super(const FloatingLyricsState()) {
    _bridge.onClosed = _onNativeClosed;
    _bridge.onOpacityChanged = (v) => setOpacity(v, fromNative: true);
    _frames?.addListener(_onFrame);
  }

  static const kEnabled = 'floating_lyrics_enabled_v1';
  static const kOpacity = 'floating_lyrics_opacity_v1';
  static const minOpacity = 0.3;

  final FloatingLyricsBridge _bridge;
  final ValueListenable<LyricsFrame>? _frames;

  bool _background = false;
  bool _showing = false;

  @visibleForTesting
  bool get isShowing => _showing;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    state = state.copyWith(
      enabled: p.getBool(kEnabled) ?? false,
      opacity: (p.getDouble(kOpacity) ?? state.opacity).clamp(minOpacity, 1.0),
    );
  }

  /// Liga/desliga. Ao ligar sem permissão, pede-a (abre as Definições) e
  /// devolve false — a interface volta a tentar quando a app regressa.
  Future<bool> setEnabled(bool on) async {
    if (on && !await _bridge.hasPermission()) {
      await _bridge.requestPermission();
      state = state.copyWith(blocked: true);
      return false;
    }
    state = state.copyWith(enabled: on, blocked: false);
    final p = await SharedPreferences.getInstance();
    await p.setBool(kEnabled, on);
    await _sync();
    return true;
  }

  Future<void> setOpacity(double v, {bool fromNative = false}) async {
    final o = v.clamp(minOpacity, 1.0);
    state = state.copyWith(opacity: o);
    if (_showing && !fromNative) await _bridge.setOpacity(o);
    final p = await SharedPreferences.getInstance();
    await p.setDouble(kOpacity, o);
  }

  /// Ciclo de vida da app: em segundo plano mostra, em frente esconde.
  Future<void> onLifecycle(AppLifecycleState s) async {
    final bg = s != AppLifecycleState.resumed;
    if (bg == _background) return;
    _background = bg;
    // A regressar das Definições depois de dar a permissão: tenta outra vez.
    if (!bg && state.blocked && await _bridge.hasPermission()) {
      state = state.copyWith(blocked: false);
    }
    await _sync();
  }

  Future<void> _sync() async {
    final want = state.enabled && _background;
    if (want && !_showing) {
      final ok = await _bridge.show(opacity: state.opacity);
      _showing = ok;
      if (!ok) {
        state = state.copyWith(blocked: true);
        return;
      }
      final f = _frames?.value;
      if (f != null) await _bridge.update(f);
    } else if (!want && _showing) {
      _showing = false;
      await _bridge.hide();
    }
  }

  void _onFrame() {
    final f = _frames?.value;
    if (_showing && f != null) unawaited(_bridge.update(f));
  }

  /// O X do overlay desliga a função (não volta a aparecer sozinha).
  void _onNativeClosed() {
    _showing = false;
    state = state.copyWith(enabled: false);
    unawaited(
      SharedPreferences.getInstance().then((p) => p.setBool(kEnabled, false)),
    );
  }

  @override
  void dispose() {
    _frames?.removeListener(_onFrame);
    _bridge.onClosed = null;
    _bridge.onOpacityChanged = null;
    super.dispose();
  }
}

/// Mantido vivo pela raiz do app. Fora do Android fica sempre desligado.
final floatingLyricsProvider =
    StateNotifierProvider<FloatingLyricsController, FloatingLyricsState>((ref) {
      final feeder = ref.watch(lyricsWidgetFeederProvider);
      final c = FloatingLyricsController(
        FloatingLyricsChannel(),
        feeder?.frame,
      );
      if (Platform.isAndroid) {
        unawaited(c.load());
        final listener = AppLifecycleListener(onStateChange: c.onLifecycle);
        ref.onDispose(listener.dispose);
      }
      return c;
    });
