# Pocket Manager V1.0.0 by KJH Productions

KJH Productions' independent editor for SONICAKE Pocket Master / Smart Box, based on [SonicMaster](https://github.com/Skyggedans/SonicMaster), upstream revision `931a68f4ee06263e1eb622ee0fccf9f84d2b9751`. Existing Flutter architecture and device-specific command data are retained. Internal `tonedock-*` file/storage identifiers preserve this work-in-progress session's data compatibility.

[Open Pocket Manager](https://kjhmusicproductions-collab.github.io/pocket-manager/). Use Chrome on macOS or Windows; exact browser/device transport compatibility still needs physical verification. The page is static; presets and recovery records stay in this browser's local storage or in files you export. Clearing site data removes local copies. No account or cloud preset sync is provided.

## P0 additions

- Reorder with the dedicated right-side grip and insertion line. Other rows shift. The pencil beside the current preset opens Rename without switching slots; double-clicking a row name also remains available. Escape cancels. Alt + Up / Down on a focused grip opens the same one-slot movement review.
- Hardware Save / Save As and overwrite operations validate the complete plan, persist a recovery backup, write, reselect, then compare content and name readback before reporting success.
- Software Library save, delete and batch import/export are separate from hardware slots. A library load changes the current live edits; Save chooses the hardware destination.
- Duplicate / initialize / restore review their destination and share the guarded transaction. Initialization uses a bypassed normal-mode template; a clone-mode template is rejected rather than claiming a bypass that the device may not honor.
- Back up all 50 User presets, export an active setlist, and keep the last three overwrite recovery points. Interrupted writes stop; Recovery retains the backup and intended drafts. The protocol does not offer an atomic multi-slot transaction.
- App-connected setlists wrap forward/backward, e.g. 01–10, including physical pedal +1/-1 notifications. Out-of-range starting slots return to the list on the next step. The hardware may briefly sound its original next slot before redirection. This does not reprogram standalone navigation or Pocket Control.

## 1.0.0 workflow improvements

Save comes first in the toolbar; Preset Manager follows, and the gear for global device settings sits at the right. Import/export live inside Preset Manager. Text captions and monospace hover tips explain these actions. The Pocket Manager logo adapts Tabler Icons List Details, and the install icons use the same SVG source.

Hover a chain block and press Space to enable/bypass it. Text inputs and modal routes are protected from this shortcut. Click a parameter number or double-click its dial to type; Option/Alt-click restores the value captured when the current preset was loaded, rather than the effect factory default. Model changes never reuse unrelated parameter scales. Management text uses the bundled OFL-licensed Inter font; hardware readouts retain their existing metrics. Hover tips do not consume touch drags, and reduced-motion settings stop decorative loading motion.

The reported move failure occurred before destination writes because a preset-name request timed out. Name reads now make up to three attempts (8/10/12 seconds), reject unrelated reply types and require all 50 User names. Cached names are never substituted for hardware verification. The physical result of this fix still requires the user's test.

See [device verification guide](docs/TESTING_1_0_0.md).

## Boundaries

No physical device was written during development. Reconnect/power-cycle persistence, firmware 1.3.3, BLE/USB transport behavior, 50-slot backup/restore and interrupted real-hardware recovery require testing. Custom IR/NAM audio binaries are **not embedded**; dependency-name checks are not binary identity checks. Keep the original assets separately. A User slot cannot be physically deleted; Initialize overwrites it. Pocket Control configuration and other Sonicake product protocols are not implemented. Smart Gain matches captured audio against a measured or entered loudness target. Calibrated suggestions can be applied to the live Preset Volume with readback before saving. CFW Stomp and Scenes expose live MIDI controls after confirming the pedal’s Stock MIDI map and channel. Firmware is not modified. See [CFW compatibility and Smart Gain boundaries](docs/CFW_COMPATIBILITY.md).

## Build and verification

Use Flutter 3.44.2. From `app/`:

```sh
flutter pub get
flutter analyze lib test web
flutter test
bash tools/build_web.sh --release --base-href /pocket-manager/
```

The build script includes the existing DSP worker; a bare Flutter web build omits that worker. GitHub Pages uses `.github/workflows/pages.yml`, branch `main`. `/build-info.json` records the deployed source SHA and preview status. Original native packaging remains historical upstream configuration and is not a released Pocket Manager installer.

The [English manual source](app/web/manual/index.html) is bundled at `manual/`. In the web app, **Settings → Manual** opens it and **Check for Updates** checks the current site. Finish active operations, resolve any unsaved edits and disconnect before applying a reload.

Each new web or installed-app launch checks the published shell before the editor starts. An open editing session can be left running while a release is published. Safari offers a Chrome handoff with a copy-link fallback. Chrome offers **Install App** through the browser’s Web Install API or its legacy install prompt. Installation uses Chrome’s own confirmation. Older browsers may show menu instructions. Fresh installs use the current Pocket Manager artwork. Chrome may ask for approval before updating the icon of an existing installation.

See [P0 acceptance](docs/p0-acceptance.md), [verification](docs/P0_VERIFICATION.md) and [hardware compatibility](docs/HARDWARE_COMPATIBILITY.md). Full local suite: 909 passed, 2 skipped due to the absent upstream local-only NAM fixture. Golden images were reviewed on macOS / Flutter 3.44.2; Linux and Windows pixel parity is unverified.

## Credits and license

Original SonicMaster copyright © 2026 Andrii Klaptsov / Skyggedans. [MIT License](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md) are preserved. See upstream for the original application's documentation and supported workflows.

[PocketEdit](https://github.com/suckyble/PocketEdit) by suckyble informed UI/workflow research. Its source and graphic assets are not copied: no explicit source license was found in the inspected repository. The new product logic and the grip/insert interaction are KJH Productions additions. The logo is based on [Tabler Icons List Details](https://github.com/tabler/tabler-icons/blob/61253b1946364dd4bb187b423eb43ff5b52ed8fd/icons/outline/list-details.svg) under the MIT license. Hardware-inspired panels and additional audio features remain future work. This is not an official SONICAKE application.
