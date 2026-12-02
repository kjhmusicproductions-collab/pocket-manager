# Pocket Manager · TEST 1.0.0 · UI/workflow preview

2026-11-28. Work in progress pending user approval. Stable V1.0.0 is not approved.

## Outcome and protected behavior

Continue the existing Flutter code and SonicMaster protocol implementation. Repair name-only saving and mouse editing before further amp/knob visual work. Modernize the background, controls, fonts, file-concept identity and Preset Manager without changing tone data, supported device capabilities or storage formats. English and Dark remain the supported interface. No firmware changes, authentication, cloud storage, telemetry or paid service is introduced. The protected personal website and other products are untouched.

Preflight: local main and GitHub main matched `258c5b79b5eef73a30d5c2857e12ec21da914eae`; GitHub Pages deployment `8117294340` used that SHA. Notion General, product record and active task were refreshed. The newest request confirms slot moves work on the user's hardware but reports rename and physical-loop failures; it does not approve a stable release. Shared KJH design/workflow sources guide local Flutter semantic mappings; no shared token fork was added.

## Affected surfaces and acceptance

- **High risk — device/read/write/recovery:** rename must save the name without model/parameter replay, preserve the original full snapshot/name in Recovery before saving, reject intervening tone changes, verify persisted tone and name, and stop on disconnect or missing acknowledgements. Reordering reuses only immutable captures obtained during that same busy-gated session, removing the duplicate pre-write name/source reads. It retains persistent backup and complete per-slot readback.
- **High risk — physical selection:** enabled setlists use the existing absolute preset-selection command, with a read-only current-index fallback every 800 ms while idle and connected. Each requested read matches its own response field, ignoring unrelated interleaved notifications. An already-current index does not reload the tone. No flash write or speculative PC offset is used for looping. Unsupported/missing index replies leave ordinary navigation intact. Hardware testing remains required; polling can briefly expose the unwanted slot. Hiding slots is a browser filter, separate from enabling looping. Standalone navigation is unchanged.
- **Medium risk — shared fields/buttons/manager:** SDK text-selection gestures restore click caret placement and mouse range selection; explicit enabled/focus semantics prevent Flutter Web from exposing disabled inputs. Numeric select-all-on-first-focus remains supported. Buttons have keyboard activation/focus states; dialogs honor reduced motion. Hardware/Library/Recovery/Setlist/Credits have distinct accessible icon tabs and hover tips. Hardware has exactly four file actions (Import, Export, Backup, Setlist); local sound saving belongs in Library. Sticky Close remains outside scrolling content.
- **Medium risk — visual assets:** Barlow UI, tabular numeric readouts, warm charcoal semantic surfaces, blue connected status, and a file/folder identity replace the person mark. Existing amp/pedal algorithm controls remain intact. "Coming soon" replaces "later". TEST is retained until explicit approval.

## Evidence and limits

- PASS: targeted rename tests assert select/save/select only, old-name/full-tone backup before save, and no save after failed backup persistence. Transaction/disconnect/failure tests remain applicable.
- PASS: interleaved read-response tests; notified and polled P10→P01 selection tests, including negative ACK behavior. These are software fixtures, not physical-device certification.
- PASS: the new enabled-field regression fails against the original field implementation and passes with the fix; text-field mouse caret/partial-range selection tests, enabled semantics, numeric input, tooltip/Space bypass and Option restore regressions; minimum/default/large manager page reachability and reduced-motion checks.
- PASS: local production-build IAB first launch, first opening of all five manager tabs at 1280×720 and 960×640, restored size, destination menu, scrolling to the end, visible Close and Escape/Tab navigation. Inline browser captures are in the development session. Hardware-only sheets use the existing synthetic widget harness; no physical pedal was connected or written.
- PASS: actual local IAB Library import of the public synthetic QA fixture, browser file download, exact JSON equality of all exported preset fields, reload persistence and actual reimport of the downloaded library archive. This is local IAB evidence, not real Windows Chrome/PWA or hardware persistence evidence.
- NOT RUN: agent-operated physical Pocket Master 1.3.3 rename/reconnect/power-cycle, final physical setlist wrap, real-platform Windows/macOS Chrome/PWA installation. User-reported successful slot moves apply only to the previously tested preview. No blanket Hardware Verified label.
- NOT APPLICABLE: authenticated/per-user cloud isolation (no accounts or server storage), extra locales/appearance modes (English/Dark only).

## Sources and asset provenance

Barlow files come from Google Fonts `ofl/barlow`, SIL OFL; notices ship in `assets/fonts/BARLOW_OFL.txt`. Folder Copy artwork comes from Google's official Material Design Icons, Apache 2.0; notice ships in `assets/images/MATERIAL_ICONS_LICENSE.txt`. Existing SonicMaster MIT copyright and credits remain. PocketEdit remains a research reference; no unlicensed source/assets were copied.

Read-only current-index fallback is independently implemented against the existing field protocol and the [Pocket Master interoperability observations](https://github.com/klotznick/pocket-master-interoperability-guide#confirmed-logical-fields). Those external hardware observations do not certify this implementation or another firmware. No external code was installed.

## Rollback and version state

Recoverable test candidates: `258c5b79b5eef73a30d5c2857e12ec21da914eae`, `a5596311a458dfcf2c941413616c681572010f11`; upstream baseline `931a68f4ee06263e1eb622ee0fccf9f84d2b9751`. These are historical preview/source points, not three invented approved versions. To roll back the public preview, deploy a reviewed build from the chosen preview SHA through the existing Pages workflow. Do not reset or clear local Library/Recovery data. Data keys and archive formats retain compatibility.


## Final software checks

PASS: full Flutter suite 921 passed / 2 skipped (missing upstream local-only NAM audio fixture); includes the Hide/Enable Loop state-and-fit regression. PASS: static analysis of lib/test/tool/web, production JavaScript plus DSP worker, and diff whitespace check. Existing per-platform pixel assumptions were reviewed for Barlow; general layout/caret/parameter/keyboard assertions remain. Goldens now load the actual Material icon font instead of square placeholders. The compiled distribution includes the original MIT license copied from the repository's canonical LICENSE.

## Latest refinement · glass panels, footer and workflow

This section supersedes the earlier preview's interaction and validation status above. It remains TEST 1.0.0; the user has not approved stable V1.0.0.

### Requested outcome and protected behavior

- Preset Volume and module parameter panels have translucent, softly graded glass surfaces and a 16 px backdrop blur. High-contrast mode uses an opaque surface. Theme rendering does not write parameter or MIDI data.
- Desktop has two fixed footer rows: operation result on the left and delayed monospace help on the right; version, Feedback and copyright below. Help clears on pointer exit and after 12 seconds. A full-operation-details sheet exposes long errors without covering knobs. Dialog help retains a bounded floating fallback. Compact phone layouts preserve their drawer footer and editing space.
- The left rail exposes Loop on/off and a direct range-settings shortcut under Smart Gain. Previous/Next sit beside the current preset name on desktop and honor setlist order and unsaved-edit cancellation. Hide remains a browser filter. User-reported app-connected physical looping works on an earlier preview; brief P11 sound/display on the pedal can still precede redirection. No standalone firmware loop is claimed.
- Hardware actions are Import, Export, Backup and Setlist settings. Export opens Current preset / Active setlist choices. Backup is for all 50 User slots plus attached originals. Library remains local computer/browser copies, separate from physical hardware slots.
- Master Volume alone can be locked. Locking reads the real value without a write; App controls then stop changing it. During an active app connection, a detected physical knob change sends the captured Master Volume command and verifies readback. Failed verification releases the lock with an error; reconnect/transport changes clear it. Restoration is polling-based and can be delayed while busy. This is not a firmware or standalone lock, and physical Pocket Master 1.3.3 testing is required.
- Unarmed hover/wheel/trackpad movement no longer edits a knob. Click the dial first to arm wheel adjustment; leaving the dial or losing focus disarms it. Mouse drag, numeric input, loaded-value Option restore and touch scrolling remain covered.
- Reverb uses a wave icon; stomp switches use a metal cap and the actual module bypass-state LED. BLE header says Bluetooth connected instead of asserting an unverified product identity; the advertised name is available in help. Actual model detection is still name based and must be checked in Settings. Pocket Control configuration remains unsupported until verified.

### Combined backup boundaries

`pocket-manager-bundle` stores a checksummed legacy preset archive, supplied original WAV/NAM/CLO files, their slot associations, per-file SHA-256 values and missing-original slot IDs in one JSON file. Recovery accepts both this bundle and legacy preset-only archives. A corrupt payload, unsafe filename, mismatched file type/slot, duplicate mapping or excessive size is rejected. Limits: 32 files, 16 MB each, 64 MB originals and 100 MB imported bundle.

The verified protocol does not read original hardware IR/NAM audio. Originals come from user attachment or a successful upload retained only in the current device connection. Replacing, clearing or renaming an asset invalidates the relevant optional cache; caches never persist large audio in localStorage or cross devices. Recovery extracts originals, then uses existing guarded preset restoration. It never silently overwrites hardware audio; direct CLO restoration is not enabled. Missing source files prevent a claim of a complete audio-inclusive backup. Firmware is excluded.

### Verification evidence

- PASS — full Flutter suite: **933 passed, 2 skipped**. The skips are the existing absent local-only NAM fixture. Tests include Master-lock positive/negative readback and disconnect, archive/audio corruption, real QA bundle parsing, hover expiry, click-before-wheel, header setlist wrap and unsaved cancellation, long filenames/errors, fixed dialog actions, resize identity, numeric caret/selection, recovery/transactions and all existing applicable regressions.
- PASS — `flutter analyze --no-pub lib test tool web`, production JavaScript plus the separately compiled DSP worker, and `git diff --check`. Wasm remains unsupported by the pre-existing bridge; the published renderer is JavaScript/CanvasKit.
- PASS — local production-build IAB first launch and first opening of Hardware/Library/Recovery/Setlist/Credits, Export scope and Backup sheets, smaller/restored viewports, scrolling to the end, fixed Close controls and actual attachment add/map/remove. The earlier first tranche also proved synthetic Library export/reimport and reload persistence. Logical 960×640 and 1280×720/800 layouts, compact keyboard and live resize are covered by widget checks; IAB browser scaling is not evidence of real Windows/macOS Chrome/PWA installation.
- PASS — actual IAB import of `docs/qa/QA_Bundle.synthetic.json`, download of its original `QA_Silence.wav`, and byte-for-byte / SHA-256 equality against the source bundle. No device was connected or written. The fixture is synthetic and contains no user data.
- NOT RUN / Requires Physical Device Testing — new rename persistence, Master lock with the actual physical knob, power-cycle/reconnect retention, complete 50-slot backup against a pedal, new-build physical loop latency, actual Bluetooth identity, USB audio, macOS/Windows Chrome and PWA installation. These do not become Hardware Verified from mocks or browser screenshots.
- NOT APPLICABLE — authentication, cloud isolation, Light mode and extra languages; these are not product capabilities.

New/changed implementation areas: `lib/model/preset_bundle.dart`; `lib/state/{preset_providers,preset_manager,original_assets,ir_upload,clone_upload}.dart`; `lib/ui/{app_footer,hover_tips,preset_backup_dialog,preset_export_dialog,preset_manager_dialog,preset_browser_page,preset_rail,top_bar,sonic_controls,knob_control,led_button,chain_view,connection_controls,preset_fields_panel,sonic_metrics}.dart`; typography/font assets and pubspec; focused tests and reviewed desktop goldens. The authoritative full file list is the Git commit. No public presets, private device captures or user feedback content is committed.

Roboto Mono comes from Google's official `google/fonts/ofl/robotomono`, SIL OFL. Font and license ship locally (`assets/fonts/RobotoMono.ttf`, `ROBOTO_MONO_OFL.txt`); no remote runtime font fetch is introduced. Existing source and asset notices remain intact.

Deployment gate: host remains GitHub Pages, source branch main. CI now runs the full suite and waits a bounded period for the uploaded artifact to be indexed before calling deploy-pages. This adds only read access to the current repository's Actions metadata, no secret, external service or permission-bypass hook. Reverting the workflow change restores the previous deployment path. The failed 305bbee attempt is historical, not a successful release; the next deployed SHA must be checked against GitHub and public build-info.json before claiming it is live.

Next validation: the user tests the new TEST build with Pocket Master 1.3.3, prioritizing Rename, Master lock/unlock and loop behavior. Smart Gain and further amp-specific visuals remain coming soon; no meter or hardware compatibility claim is fabricated.

### Linux visual gate repair

The first full Ubuntu CI run (46136891274) passed analysis and 930 functional tests but failed three macOS-only exact-pixel fixtures: connected page 1.48%, disconnected page 0.65%, and legacy toggle 0.44%. Deployment correctly stopped. Run 46137200445 retained the actual/expected/diff PNGs for review. The three actual Linux renders were visually reviewed against the macOS fixtures: geometry, visible actions, text content, glass panels, bypass state and fixed footer are retained; differences follow text/icon raster edges. The legacy standalone toggle fixture intentionally uses the test font; real embedded typography is checked by the full-page fixtures.

Linux now selects separately reviewed exact-pixel PNGs in `test/ui/goldens/linux`; macOS keeps its original fixtures. No tolerance was increased and no test was skipped. macOS's three visual checks still pass. Windows screenshot rendering remains unverified. The following CI run must pass the entire 933-test applicable suite, production build and deployment gates before a live claim.

### Pages artifact handoff repair

Run 46137524454 passed all 933 Flutter tests, analysis and production build, but the official deploy action's runtime artifact listing returned zero even while REST exposed artifact 15259419800 for that exact run/SHA. A REST readiness wait did not solve this mismatch.

The workflow now passes the upload action's exact artifact ID to a small reviewed deployment script. It validates the artifact's name, run, SHA, branch, expiry/size and the existing Pages host/mode, then uses GitHub's same Pages API and ephemeral OIDC protection. It emits success only after Pages status readback and cancels after a bounded timeout. It never logs credentials or adds secret storage, hosts, scopes, external services or paid APIs. Provenance: [official deploy action API client](https://github.com/actions/deploy-pages/blob/main/src/internal/api-client.js), [official deployment lifecycle](https://github.com/actions/deploy-pages/blob/main/src/internal/deployment.js), and [GitHub Script](https://github.com/actions/github-script). Restore the prior workflow/deploy action to roll back this CI-only adapter; product data and device protocol are unchanged. Nine Node regression checks cover source mismatch, wrong branch, masked OIDC, terminal failure and cancellation; the next real run remains required for a live deployment claim.

## Simplification follow-up · TEST 1.0.0 build 2 (work in progress)

Latest user intent supersedes the five manager tabs: center the preset toolbar against the entire window; preserve name → Rename → Next → Save order; Settings left of Connect; fold local copies into Hardware without deleting storage; Recovery becomes a quiet lower-left action; Range opens a small modal from the main rail; credits move below Settings; footer Feedback becomes small and centered. Shared knob/LED rendering may change, but parameter ranges, MIDI mappings, text entry, Option restoration, drag, backup and readback protections remain unchanged. No DSP, auth, languages, theme modes or external services are added.

Preflight refreshed General, current product/task and all four canonical local design/workflow sources. main and the public build marker match d1478bd; Pages deployment 8128458508 and Actions 46138231331 succeeded. Stable V1.0.0 remains unapproved. CodexBar CLI reports approximately 15% weekly remaining; the validated preceding stage was deployed first. This follow-up must pass long-name/spacing/center alignment, first-open/default/minimum/restored sheets, state/connection identity, numeric/reset/bypass, file round trip and the applicable release gates. Library data and legacy archives stay compatible; removing navigation does not delete data.


### Build 2 software gate

Implemented: the centered desktop toolbar orders Previous, name, Rename, Next, Save and Manager; Settings precedes Connect. Modified named User slots use direct guarded Save, while clean/factory slots and Option-click open Save As. Hardware Manager folds local copies into an expandable section and keeps Recovery at the lower left, with no Library/Setlist/Credits tabs. Range has a separate Apply/Cancel sheet; changes persist before state updates. Settings credits work offline. Range Apply and Settings Close remain outside scrolling content. Small centered Feedback/copyright and a separate status/tips row retain full-error access. Shared metal dial indicators follow the existing parameter fraction, and the state-driven LED/stomp controls respect reduced motion.

PASS: 943 Flutter tests, 2 existing absent-fixture skips; static analysis; production JS and DSP-worker build; nine deployment-adapter tests; diff whitespace check. New coverage verifies exact desktop toolbar centering/order and first-open/expanded Manager, Recovery, Range and offline Settings at 568×320, 852×393, 768×1024, 1024×768, 960×640 and 1280×800. Existing keyboard, numeric input, Option restore, wheel arming, resize identity, file-integrity, guarded-write and recovery checks remain active. macOS exact-pixel snapshots were visually reviewed, including footer separation, knob direction and reachable controls. Linux snapshots still require review from CI before deployment may pass.

Supported visual scope remains English/Dark. Phones retain the landscape editor and portrait rotation prompt; below the 640 px editor minimum the established horizontal scroll is intentional. iPad portrait and landscape use the compact/regular layout respectively. Real iOS/Android/Windows browsers, installation, Bluetooth availability, device knob lock and hardware save/readback are NOT RUN / Requires Physical Device Testing; viewport and mock tests do not establish these claims. Full automatic IR/NAM hardware readback remains unavailable; backups include the originals supplied by the user or retained from verified uploads. No stable-release promotion is made.

Rollback checkpoint: d1478bd9489580447df2e059d9b9cd76d7f480ca, main, Actions 46138231331, Pages 8128458508, public build marker verified. This is a recoverable test preview, not an approved correct version. The latest build 2 deployment/source will be recorded after its CI and public readback succeed.


Build 2 final visual review: CI 46140114959 passed 941 functional/other checks and stopped at the two intentionally changed desktop snapshots. Both Linux actual images were individually reviewed against the macOS layout: toolbar order/center, visible controls, correct dial indication, separate footer text, and connected/disconnected states match the intended design. Only those two exact Linux baselines were updated, without tolerance changes. Slot tools are now collapsed on first opening; browser inspection at 1280×720, 960×640, 768×1024 and 852×393 confirmed clearer manager spacing and pinned Close. Offline Settings was inspected at 568×320, including scroll to the end with Close still visible. Resizing briefly exposes stale raster content until the next frame; the settled views were checked. These are in-app browser viewport checks, not real mobile or physical-device certification.


## Build 3 · Rename placement correction

The user's latest instruction supersedes build 2's icon order: Previous → preset number/name → Next → Rename pencil → Save → Manager. This only moves the existing Rename control; it retains its action, hit target, keyboard semantics, unsaved guard and MIDI behavior. The focused ordering regression checks the winning order at 960, 1280 and 1440 px; existing compact controls remain unchanged.

Build 2 was successfully deployed before this correction: fe668e9ef93d59c610fa88d36ea320ddaec82347, Actions 46140521974, Pages deployment 8128762768. Public build-info, GitHub main and source matched; the public browser showed TEST 1.0.0+2 and the simplified manager. All 943 tests and build gates passed. A supplementary browser file-chooser check timed out, so no new import round-trip success is claimed from that attempt. Earlier real synthetic bundle byte verification and current software file tests remain valid. Build 2 is a rollback preview, not an approved stable release.


### Final build 3 feedback

Factory/User segments use a narrower 200 px group and a 34 px desktop face (compact retains its existing 40 px size). Feedback is text only. The compact drawer adds a separate edge/shadow above its scrim, matches slide/fade timing and disables both motions when Reduce Motion is requested; the original element identity, focus, Back handling, hit blocking and remembered scroll position stay intact.

A Smart Box transport label is now explicitly ambiguous: Pocket Master can advertise that same name. Auto displays Unconfirmed and gates the known shared editor connection to the conservative Pocket Master capability subset. The exact advertised transport name remains visible as such; it is not presented as verified model identity. Manual Pocket Master/Smart Box selection is available even offline and remains persisted. Pocket Control/QCT-4 still cannot enter the amp-editor protocol. Unknown names retain rejection. Tests cover shared BLE/USB ambiguity, the conservative effective model and explicit manual override. A physical identity-query protocol has not been verified; this update does not claim reliable identity from the shared label or universal Sonicake compatibility.


Final build 3 Linux gate: Actions 46142584984 passed 941 checks and stopped at the two desktop snapshots changed by the requested bank-button size, Rename order and text-only Feedback. Both actual Linux PNGs were individually reviewed against the intended macOS render; controls, spacing and footer are correct. These exact two fixtures are updated with no tolerance increase or skipped check. Current full local regressions remain 943 PASS / 2 existing fixture SKIP, analysis and production build PASS. The next full CI and public source readback remain required before a new live claim.


## Build 4 · hardware selection follow-up

Build 3 successfully deployed dfbff9556770956a26f728f8affbbfc45cf990cc (Actions 46142940284, Pages 8129080011); public build-info confirms TEST 1.0.0+3. It remains a recoverable preview pending hardware/user approval.

New user feedback reports stale or missing editors after physical preset changes. Older async state-read results are now rejected after a newer request, slot change, service replacement, disconnect epoch or unmount. Switching between clone and regular amp presets also repairs the selected editor id. An idle read-only selection fallback runs without Setlist mode on the existing 2-second heartbeat; transaction guards remain unchanged and no preset write is added. Controlled-completion regression checks prove an older failed read cannot clear the latest successful editor, and a clone-to-regular preset returns to AMP editing. Physical rapid-switch behavior still requires device verification.

Unsaved asterisks are removed from preset and module titles in favor of stronger text weight; modified state and overwrite guards remain. Factory/User adopts an ivory/charcoal flat selection style using the shared semantic palette, instead of the inherited brown hardware gradient. Other DSP/parameter controls remain unchanged. No stable version is promoted.


Build 4 local gate: 946 PASS / 2 existing fixture SKIP, static analysis and production JS/DSP-worker build PASS, diff check PASS. Additional regression verifies normal navigation and blank-editor recovery while Setlist looping is disabled. Solicited dump echoes apply only through the guarded read owner. The ivory/charcoal bank selection was visually reviewed in the macOS snapshot. Pending Linux review and public deployment/source readback; all physical-device fixes remain Requires Physical Device Testing.


Build 4 Linux review: Actions 46162948492 passed 945 checks and failed only the intentionally changed connected-page snapshot. Its exact actual render was visually reviewed: the ivory/charcoal Factory/User control, text-only footer, toolbar order, panel alignment and all visible actions match the intended macOS layout. The one Linux fixture is updated, with no tolerance increase or skipped test. Full CI still gates deployment. New sync behavior remains Software Verified / Requires Physical Device Testing.

## Build 5 · filtered slot movement and interaction polish (work in progress)

User feedback confirms Build 4 followed a physical preset switch during their check. This is a limited real-device observation, not approval of V1.0.0 or verification of save/reorder. Antigravity left uncommitted work on `feature/antigravity-pocket-manager`; its UI changes are being reviewed and repaired, not accepted mechanically. A local untracked personal preset under `docs/presets/` is excluded from public code and deployment.

Requested outcome: retain Hide and range choices across restart; allow the dedicated User grip to reorder while Hide/loop is active, with insertion markers and a confirmation that reflects *physical* affected slots; center the compact preset toolbar in Manager → Previous → name → Next → Rename → Save order without clipped controls; keep hover help to 10 seconds with legible glass styling; show an active bypass switch as pressed; use original delay/reverb symbols. Protected behavior: 50 fixed hardware slots, search filtering blocks ambiguous drag, no write before confirmation/backup, full readback remains mandatory, failed writes retain Recovery, same-slot rename path is not changed, personal presets never enter public artifacts. The hardware move screenshot has a truncated readback mismatch; the complete differing field is still needed before altering the write protocol.

Affected surfaces: persisted preset settings and startup; User rail filtering/drag/keyboard reorder; title bar at regular, minimum and restored sizes; footswitch/bypass and help; two SVGs; the status/Recovery flow. Acceptance: focused and full Flutter tests, exact visual baselines, static analysis, production JS plus DSP worker, diff check, and GitHub Pages source/build marker readback. Physical Pocket Master 1.3.3 write/readback and other-device support remain user testing gates; a mock cannot establish them.

Firmware steering: the user now runs Pocket Master CFW 1.1.2 (their linked CFW editor). Its primary [manual](https://pocketmaster-cfw.guitar-training-generator.com/manual/) documents native preset-order mapping, scenes, ten IR/Clone slots, extra models/Global EQ, and intentional sound differences for A/B Chorus and Clone + IR. The existing Pocket Manager stock snapshot does not cover those CFW-only fields, so replaying it could discard sound data even if stock fields match. Until the 1.1.2 protocol and a complete round trip are verified, the user-confirmed firmware profile permits only stock 1.3.3 preset writes and app-mediated Setlist routing; CFW and unconfirmed profiles are read-only for preset edits, Save, Rename, reorder, duplicate, initialize and restore, and pause the remembered stock Setlist loop without erasing its range. Full backup claims are paused. CFW current-preset export is marked diagnostic-only and cannot be reimported as a complete preset. This is a protective compatibility boundary, not CFW feature completion. The app does not flash firmware. The user's ten private exports were inspected locally only; KJH DRV uses User Profile 3 Clone plus enabled Double 2x12 IR, matching a documented CFW sound difference. KJH TREM uses a normal Voks 30N amp, Jazz 2x12 IR, GT EQ 2 and Tremolo; its smaller difference remains unproven. No private preset is included in the public build.
