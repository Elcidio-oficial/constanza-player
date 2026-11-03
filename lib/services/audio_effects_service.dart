import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Modo espacial do som.
enum SpatialMode { off, threeD, eightD }

/// Tudo o que o motor de efeitos precisa numa só chamada.
@immutable
class EqSettings {
  const EqSettings({
    required this.enabled,
    required this.bands,
    this.preamp = 0,
    this.bassBoost = 0,
    this.virtualizer = 0,
    this.spatial = SpatialMode.off,
    this.spatialIntensity = 5,
    this.rotationSeconds = 8,
  });

  final bool enabled;

  /// 10 bandas em dB (31 Hz … 16 kHz).
  final List<double> bands;
  final double preamp; // dB
  final double bassBoost; // 0–10
  final double virtualizer; // 0–10
  final SpatialMode spatial;
  final double spatialIntensity; // 0–10
  final double rotationSeconds; // uma volta no 8D

  Map<String, Object> toArgs() => {
    'enabled': enabled,
    'bands': [for (final b in bands) b.toDouble()],
    'preamp': preamp.toDouble(),
    'bass': bassBoost.toDouble(),
    'virtualizer': virtualizer.toDouble(),
    'spatial': switch (spatial) {
      SpatialMode.off => 'off',
      SpatialMode.threeD => '3d',
      SpatialMode.eightD => '8d',
    },
    'intensity': spatialIntensity.toDouble(),
    'rotation': rotationSeconds.toDouble(),
  };
}

/// Efeitos de áudio nativos (ver AudioEffectsPlugin.kt): EQ de 10 bandas com
/// limitador no Android 9+, Bass Boost, Virtualizer e modos 3D/8D.
class AudioEffectsService {
  static const _channel = MethodChannel('com.constanza.audio_effects');

  static bool _initialized = false;

  /// `true` quando o aparelho usa o motor profissional (Android 9+). Sem ele
  /// não há 8D nem limitador; o EQ cai para as bandas do sistema.
  static bool proEngine = true;

  /// Liga os efeitos à sessão de áudio do player.
  static Future<void> init(int sessionId) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'init',
        {'sessionId': sessionId},
      );
      _initialized = true;
      proEngine = result?['pro'] as bool? ?? false;
    } catch (e) {
      debugPrint('[AudioEffects] init error: $e');
    }
  }

  static Future<void> apply(EqSettings s) async {
    if (!_initialized) return;
    try {
      await _channel.invokeMethod('apply', s.toArgs());
    } catch (e) {
      debugPrint('[AudioEffects] apply error: $e');
    }
  }

  static Future<void> release() async {
    if (!_initialized) return;
    try {
      await _channel.invokeMethod('release');
      _initialized = false;
    } catch (e) {
      debugPrint('[AudioEffects] release error: $e');
    }
  }
}
