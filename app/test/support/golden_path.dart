import 'dart:io';

/// Reviewed host-specific raster output, with exact pixel comparisons.
/// macOS originals remain the baseline on other unverified hosts.
String hostGoldenPath(String fileName) =>
    Platform.isLinux ? 'goldens/linux/$fileName' : 'goldens/$fileName';
