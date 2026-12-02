import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path_provider/path_provider.dart';

import 'package:constanza_player/presentation/widgets/controls/control_style.dart';
import 'package:constanza_player/services/settings_storage_service.dart';

/// Estilo dos botões de reprodução, guardado e partilhado com os widgets.
class ControlStyleNotifier extends StateNotifier<ControlStyle> {
  ControlStyleNotifier() : super(_load());

  static const storageKey = 'constanza_control_style';

  static ControlStyle _load() {
    // Padrão de fábrica: "Só ícones".
    if (!SettingsStorageService.isInitialized) return ControlStyle.glyph;
    final i =
        SettingsStorageService.safePrefs.getInt(storageKey) ??
        // Quem já usava a app sem nunca escolher fica no Clássico.
        (SettingsStorageService.hadDataAtLaunch
            ? ControlStyle.classic.index
            : ControlStyle.glyph.index);
    return i >= 0 && i < ControlStyle.values.length
        ? ControlStyle.values[i]
        : ControlStyle.classic;
  }

  Future<void> set(ControlStyle style) async {
    state = style;
    if (SettingsStorageService.isInitialized) {
      await SettingsStorageService.safePrefs.setInt(storageKey, style.index);
    }
  }

  /// Relê do armazenamento (restauro de backup).
  void reload() => state = _load();
}

final controlStyleProvider =
    StateNotifierProvider<ControlStyleNotifier, ControlStyle>(
      (ref) => ControlStyleNotifier(),
    );

/// Gera as imagens dos botões no estilo atual e entrega-as aos widgets do
/// ecrã inicial (que são nativos e não correm Flutter).
abstract final class WidgetControlSync {
  static const _channel = MethodChannel(
    'com.constanza.constanza_player/widget',
  );
  static String? _lastKey;

  /// Tamanho das imagens: chega para o maior botão (52 dp a 3,5×).
  static const int _px = 192;

  /// Tinta dos widgets: segue o tema do sistema, como os próprios widgets.
  static Color inkFor(Brightness system) => system == Brightness.dark
      ? const Color(0xFFEDE9F2)
      : const Color(0xFF1C1B20);

  static Future<void> sync({
    required ControlStyle style,
    required Color accent,
    required Brightness systemBrightness,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final key = '${style.index}_${accent.toARGB32()}_${systemBrightness.index}';
    if (key == _lastKey) return;
    _lastKey = key;
    try {
      if (style == ControlStyle.classic) {
        await _channel.invokeMethod('setControlStyle', {'style': 0});
        return;
      }
      final colors = ControlColors.of(accent, inkFor(systemBrightness));
      final dir = Directory(
        '${(await getApplicationSupportDirectory()).path}/widget_controls',
      );
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      final paths = <String, String>{};
      for (final (name, glyph) in [
        ('play', ControlGlyph.play),
        ('pause', ControlGlyph.pause),
        ('prev', ControlGlyph.previous),
        ('next', ControlGlyph.next),
      ]) {
        final bytes = await renderPng(style, glyph, colors, _px);
        // Nome com a chave: o nativo guarda as imagens em cache por caminho.
        final f = File('${dir.path}/${name}_$key.png');
        await f.writeAsBytes(bytes, flush: true);
        paths[name] = f.path;
      }
      await _channel.invokeMethod('setControlStyle', {
        'style': style.index,
        ...paths,
      });
    } catch (e) {
      _lastKey = null;
      debugPrint('[WidgetControlSync] $e');
    }
  }

  /// PNG de um botão, com fundo transparente.
  static Future<Uint8List> renderPng(
    ControlStyle style,
    ControlGlyph glyph,
    ControlColors colors,
    int px,
  ) async {
    final recorder = ui.PictureRecorder();
    ControlPainter(
      style: style,
      glyph: glyph,
      colors: colors,
    ).paint(Canvas(recorder), Size.square(px.toDouble()));
    final picture = recorder.endRecording();
    final image = await picture.toImage(px, px);
    picture.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }
}
