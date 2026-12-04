import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Pages serves this app in a project subdirectory. Give the package plugin an
/// absolute app URL rather than relying on the engine's relative asset URL.
Future<PackageInfo> loadProductInfo() {
  const version = String.fromEnvironment('POCKET_MANAGER_VERSION');
  const build = String.fromEnvironment('POCKET_MANAGER_BUILD');
  if (kIsWeb && version.isNotEmpty && build.isNotEmpty) {
    return Future.value(
      PackageInfo(
        appName: 'Pocket Manager',
        packageName: 'sonicmaster',
        version: version,
        buildNumber: build,
      ),
    );
  }
  return PackageInfo.fromPlatform(
    baseUrl: kIsWeb ? Uri.base.resolve('./').toString() : null,
  );
}
