#!/usr/bin/env bash
#
# Builds the Flutter Web bundle together with the DSP Web Worker.
#
# The worker is a SEPARATE Dart entry point (web/dsp_level_worker.dart) — `flutter
# build web` only compiles lib/main.dart, so it never reaches the worker. We
# compile it explicitly to web/dsp_level_worker.dart.js first; because it already
# lives under web/, the subsequent `flutter build web` copies the emitted JS into
# build/web/ alongside main.dart.js, where `Worker('dsp_level_worker.dart.js')`
# loads it at runtime (see lib/protocol/clo_worker_web.dart). The coordinator
# spawns a pool of these, one probe level per worker, to parallelize the WaveNet.
#
# (dart2wasm for the worker was tried and is SLOWER than dart2js for this
# WaveNet-inference workload, so the worker stays on dart2js.)
#
# Run from anywhere; paths are resolved relative to the app dir.
set -euo pipefail

cd "$(dirname "$0")/.."

echo '==> Compiling DSP web worker -> web/dsp_level_worker.dart.js'
dart compile js web/dsp_level_worker.dart -o web/dsp_level_worker.dart.js

echo '==> Building Flutter web bundle (--no-tree-shake-icons)'
# Extra args are forwarded to `flutter build web` (e.g. --base-href /SonicMaster/
# for GitHub Pages project sites).
product_version=$(awk '/^version:/ {print $2; exit}' pubspec.yaml)
if [[ ! "$product_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]]; then
  echo 'Invalid product version in pubspec.yaml' >&2
  exit 1
fi
flutter build web --no-tree-shake-icons \
  --dart-define="POCKET_MANAGER_VERSION=${product_version%+*}" \
  --dart-define="POCKET_MANAGER_BUILD=${product_version##*+}" "$@"

node tools/prepare_web_launch.cjs build/web

# Keep the upstream permission/copyright notice with the compiled distribution.
cp ../LICENSE build/web/LICENSE.txt

echo '==> Done. Worker bundled at build/web/dsp_level_worker.dart.js'
