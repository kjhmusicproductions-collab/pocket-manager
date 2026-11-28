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
