import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'app.dart';
import 'config/api_config.dart';
import 'config/app_prefs.dart';
import 'config/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final isDesktop = kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;
  PaintingBinding.instance.imageCache
    ..maximumSize = 120
    ..maximumSizeBytes = (isDesktop ? 80 : 50) * 1024 * 1024;

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: AppTheme.background,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  timeago.setLocaleMessages('es', timeago.EsMessages());
  Intl.defaultLocale = 'es';
  await Future.wait([
    initializeDateFormatting('es'),
    ApiConfig.load(),
    AppPrefs.load(),
  ]);
  runApp(const ProviderScope(child: CarviGymApp()));
}
