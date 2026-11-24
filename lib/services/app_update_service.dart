import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:constanza_player/l10n/gen/app_localizations.dart';

/// Aviso de nova versão na Play Store (Play In-App Updates).
///
/// Só funciona quando o app foi instalado pela Play Store: num APK instalado à
/// mão a Play não reconhece a instalação e a verificação falha em silêncio.
class AppUpdateService {
  static const _storeUrl =
      'https://play.google.com/store/apps/details?id=com.constanza.constanza_player';

  /// Uma verificação por arranque do app.
  static bool _checked = false;

  static Future<void> checkAndPrompt(BuildContext context) async {
    if (_checked || !Platform.isAndroid || !kReleaseMode) return;
    _checked = true;
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability != UpdateAvailability.updateAvailable) {
        return;
      }
      if (!context.mounted) return;
      final l10n = AppLocalizations.of(context);
      final update = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.system_update_rounded),
          title: Text(l10n.updateAvailableTitle),
          content: Text(l10n.updateAvailableMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.updateLater),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.updateNow),
            ),
          ],
        ),
      );
      if (update == true) await _openStore(info);
    } catch (e) {
      debugPrint('[AppUpdateService] check failed: $e');
    }
  }

  /// Ecrã de atualização da própria Play; se não estiver disponível, abre a
  /// página do app na Play Store.
  static Future<void> _openStore(AppUpdateInfo info) async {
    try {
      if (info.immediateUpdateAllowed) {
        await InAppUpdate.performImmediateUpdate();
        return;
      }
    } catch (e) {
      debugPrint('[AppUpdateService] immediate update failed: $e');
    }
    await launchUrl(Uri.parse(_storeUrl), mode: LaunchMode.externalApplication);
  }
}
