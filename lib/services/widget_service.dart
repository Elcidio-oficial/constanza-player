import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Updates the Android home screen widget with current playback info,
/// and dispatches actions originated from the widget back to the app.
class WidgetService {
  static const _channel = MethodChannel(
    'com.constanza.constanza_player/widget',
  );

  static VoidCallback? _onToggleFavorite;
  static VoidCallback? _onCycleRepeatMode;
  static VoidCallback? _onPlayPause;
  static VoidCallback? _onNext;
  static VoidCallback? _onPrevious;
  static void Function(String route)? _onNavigate;
  static bool _handlerRegistered = false;

  static void _ensureHandlerRegistered() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'toggleFavorite':
          _onToggleFavorite?.call();
          return null;
        case 'cycleRepeatMode':
          _onCycleRepeatMode?.call();
          return null;
        case 'mediaAction':
          // Botões play/próxima/anterior dos widgets. Devolve `true` só se havia
          // quem tratasse — senão o nativo cai no ACTION_MEDIA_BUTTON.
          return _runMediaAction(call.arguments as String?);
        case 'navigate':
          final route = call.arguments as String?;
          if (route != null) _onNavigate?.call(route);
          return null;
      }
      return null;
    });
  }

  /// Registra callbacks invocados quando o utilizador clica nos botões
  /// favorito/repeat/reprodução dos widgets do ecrã inicial.
  static void registerActionHandlers({
    required VoidCallback onToggleFavorite,
    required VoidCallback onCycleRepeatMode,
    required VoidCallback onPlayPause,
    required VoidCallback onNext,
    required VoidCallback onPrevious,
  }) {
    _onToggleFavorite = onToggleFavorite;
    _onCycleRepeatMode = onCycleRepeatMode;
    _onPlayPause = onPlayPause;
    _onNext = onNext;
    _onPrevious = onPrevious;
    _ensureHandlerRegistered();
  }

  static bool _runMediaAction(String? action) {
    final cb = switch (action) {
      'playPause' => _onPlayPause,
      'next' => _onNext,
      'previous' => _onPrevious,
      _ => null,
    };
    cb?.call();
    return cb != null;
  }

  /// Arranque sem ecrã por um botão de widget (app limpo dos recentes): o
  /// nativo arrancou o motor e deixou a ação pendente. [restore] carrega a
  /// última música antes de a ação correr. Não depende da árvore de widgets —
  /// sem activity o Flutter não desenha frames.
  static Future<void> runPendingMediaAction(
    Future<void> Function() restore,
  ) async {
    try {
      final action = await _channel.invokeMethod<String>(
        'consumePendingMediaAction',
      );
      if (action == null) return;
      await restore();
      _runMediaAction(action);
    } catch (e) {
      debugPrint('[WidgetService] runPendingMediaAction error: $e');
    }
  }

  /// Regista o handler de navegação por deeplink e drena qualquer rota
  /// pendente que o widget tenha pedido antes do app estar pronto.
  static void registerNavigationHandler(
    void Function(String route) onNavigate,
  ) {
    _onNavigate = onNavigate;
    _ensureHandlerRegistered();
    _channel
        .invokeMethod<String>('consumePendingRoute')
        .then((route) {
          if (route != null) onNavigate(route);
        })
        .catchError((Object e) {
          debugPrint('[WidgetService] consumePendingRoute error: $e');
        });
  }

  static Future<void> update({
    required String title,
    required String artist,
    required bool isPlaying,
    required bool isFavorite,
    required int repeatMode,
    String? artworkPath,
  }) async {
    try {
      await _channel.invokeMethod('updateWidget', {
        'title': title,
        'artist': artist,
        'isPlaying': isPlaying,
        'isFavorite': isFavorite,
        'repeatMode': repeatMode,
        if (artworkPath != null) 'artworkPath': artworkPath,
      });
    } catch (e) {
      debugPrint('[WidgetService] update error: $e');
    }
  }

  /// Linhas do widget Letra (só é chamado quando a linha cantada muda).
  static Future<void> updateLyric({
    required String prev,
    required String cur,
    required String next,
  }) async {
    try {
      await _channel.invokeMethod('updateLyricWidget', {
        'prev': prev,
        'cur': cur,
        'next': next,
      });
    } catch (e) {
      debugPrint('[WidgetService] lyric update error: $e');
    }
  }
}
