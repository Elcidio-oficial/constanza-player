import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// O que a letra flutuante mostra num instante: a linha cantada, a
/// seguinte e (se houver) a tradução do utilizador de cada uma.
@immutable
class LyricsFrame {
  const LyricsFrame({
    this.current = '',
    this.next = '',
    this.currentTr,
    this.nextTr,
    this.title = '',
    this.before = const [],
    this.after = const [],
  });

  /// Linhas anteriores à atual (mais antiga primeiro) e seguintes à
  /// [next]: enchem o cartão quando ele é alto.
  final List<String> before;
  final List<String> after;

  final String current;
  final String next;
  final String? currentTr;
  final String? nextTr;

  /// Título da música: aparece quando não há letra sincronizada.
  final String title;

  Map<String, Object?> toMap() => {
    'cur': current,
    'next': next,
    'curTr': currentTr,
    'nextTr': nextTr,
    'title': title,
    'before': before,
    'after': after,
  };

  @override
  bool operator ==(Object other) =>
      other is LyricsFrame &&
      other.current == current &&
      other.next == next &&
      other.currentTr == currentTr &&
      other.nextTr == nextTr &&
      other.title == title &&
      listEquals(other.before, before) &&
      listEquals(other.after, after);

  @override
  int get hashCode => Object.hash(
    current,
    next,
    currentTr,
    nextTr,
    title,
    Object.hashAll(before),
    Object.hashAll(after),
  );
}

/// Ponte com a letra flutuante nativa (system overlay, Android).
///
/// Abstrata para os testes poderem trocar a implementação; em plataformas
/// sem overlay a [FloatingLyricsChannel] é um no-op seguro.
abstract class FloatingLyricsBridge {
  Future<bool> hasPermission();
  Future<void> requestPermission();

  /// Mostra (idempotente). `false` = sem permissão ou o sistema recusou.
  Future<bool> show({required double opacity});
  Future<void> hide();
  Future<void> update(LyricsFrame frame);
  Future<void> setOpacity(double opacity);

  /// Chamado quando o utilizador fecha o overlay no X.
  set onClosed(VoidCallback? cb);

  /// Chamado quando o utilizador muda a transparência no próprio overlay.
  set onOpacityChanged(ValueChanged<double>? cb);
}

class FloatingLyricsChannel implements FloatingLyricsBridge {
  FloatingLyricsChannel() {
    if (_supported) {
      _channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'onClosed':
            _onClosed?.call();
          case 'onOpacity':
            final v = (call.arguments as num?)?.toDouble();
            if (v != null) _onOpacity?.call(v);
        }
        return null;
      });
    }
  }

  static const _channel = MethodChannel(
    'com.constanza.constanza_player/floating_lyrics',
  );

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  VoidCallback? _onClosed;
  ValueChanged<double>? _onOpacity;

  @override
  set onClosed(VoidCallback? cb) => _onClosed = cb;

  @override
  set onOpacityChanged(ValueChanged<double>? cb) => _onOpacity = cb;

  Future<T?> _call<T>(String method, [Object? args]) async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } catch (e) {
      debugPrint('[FloatingLyrics] $method: $e');
      return null;
    }
  }

  @override
  Future<bool> hasPermission() async =>
      await _call<bool>('hasPermission') ?? false;

  @override
  Future<void> requestPermission() => _call('requestPermission');

  @override
  Future<bool> show({required double opacity}) async =>
      await _call<bool>('show', {'opacity': opacity}) ?? false;

  @override
  Future<void> hide() => _call('hide');

  @override
  Future<void> update(LyricsFrame frame) => _call('update', frame.toMap());

  @override
  Future<void> setOpacity(double opacity) =>
      _call('setOpacity', {'opacity': opacity});
}
