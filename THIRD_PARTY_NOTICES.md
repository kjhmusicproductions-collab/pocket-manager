# Third-party notices

SonicMaster is licensed under the MIT License (see [LICENSE](LICENSE)). It
bundles and/or depends on third-party components under their own licenses,
acknowledged below.

## Bundled assets

### Oswald (font)

Copyright 2016 The Oswald Project Authors
(https://github.com/googlefonts/OswaldFont)

Licensed under the SIL Open Font License, Version 1.1. The `Oswald.ttf` file is
embedded in the application; the full license text ships alongside it at
[`app/assets/fonts/OFL.txt`](app/assets/fonts/OFL.txt) and is reproduced in the
distributed packages.

### Tabler Icons — List Details

Copyright (c) 2020-2026 Paweł Kuna. The Pocket Manager logo adapts the
[original List Details SVG](https://github.com/tabler/tabler-icons/blob/61253b1946364dd4bb187b423eb43ff5b52ed8fd/icons/outline/list-details.svg) with Pocket Manager colors and an active preset indicator.
The full MIT license ships at [`app/assets/images/TABLER_ICONS_LICENSE.txt`](app/assets/images/TABLER_ICONS_LICENSE.txt)
with the SVG and its raster derivatives.

## Test fixtures

### Noto Sans Symbols 2 (font subset)

Copyright 2022 The Noto Project Authors
(https://github.com/notofonts/symbols)

Licensed under the SIL Open Font License, Version 1.1. A one-glyph subset
(U+2731) is used only by the test suite and is not part of the application:
[`app/test/fixtures/fonts/noto_sans_symbols2_u2731.ttf`](app/test/fixtures/fonts/noto_sans_symbols2_u2731.ttf).
Its provenance and license note are in
[`app/test/fixtures/fonts/NOTICE.md`](app/test/fixtures/fonts/NOTICE.md).

## Dependencies

The application links Dart/Flutter packages and native Rust crates, each under
its own license (predominantly BSD-3-Clause, MIT, and Apache-2.0):

- Flutter/Dart packages — see each package's entry on https://pub.dev and the
  license bundle Flutter generates (`flutter build` / the in-app licenses page).
- Native FFI plugins and crates — `flutter_midir` (midir), `flutter_btleplug`
  (btleplug), `flutter_rust_bridge`, `realfft`, `serde`/`serde_json`; see each
  crate's license on https://crates.io.

Run `flutter pub deps` / inspect `Cargo.lock` for the exact resolved versions.

## Added UI font — Inter

Inter copyright Rasmus Andersson, licensed under SIL Open Font License 1.1. Official source: https://github.com/google/fonts/tree/main/ofl/inter. The exact license is bundled at app/assets/fonts/INTER_OFL.txt. Management text uses Inter; existing hardware parameter displays retain Oswald.
