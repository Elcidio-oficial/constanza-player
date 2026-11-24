import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'package:constanza_player/l10n/gen/app_localizations.dart';

/// Delegados de tradução da app. A lista gerada pelo gen-l10n
/// (`AppLocalizations.localizationsDelegates`) usa os delegados antigos do
/// flutter_localizations, que o MaterialApp do material_ui não reconhece
/// ("locale pt is not supported"). Use sempre esta.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
];
