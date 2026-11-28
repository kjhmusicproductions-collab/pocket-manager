import 'package:flutter/services.dart';

/// Loads the bundled Oswald, so text lays out with the app's real metrics
/// (1.482-em lines) instead of the test font. Every test that pins a height,
/// a width or an overflow depends on it.
Future<void> loadOswald() async {
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await (FontLoader(
    'RobotoMono',
  )..addFont(rootBundle.load('assets/fonts/RobotoMono.ttf'))).load();
  final ui = FontLoader('Barlow')
    ..addFont(rootBundle.load('assets/fonts/Barlow-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Barlow-Medium.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Barlow-SemiBold.ttf'));
  await ui.load();
  final loader = FontLoader('Oswald')
    ..addFont(rootBundle.load('assets/fonts/Oswald.ttf'));

  await loader.load();
  await (FontLoader(
    'Inter',
  )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
}
