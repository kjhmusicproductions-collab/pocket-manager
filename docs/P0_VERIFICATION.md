# Pocket Manager P0 verification — test preview

Updated 2026-11-28, Asia/Taipei. Status: work in progress. User explicitly requested a GitHub-hosted test version. This authorization permits the preview deployment; it does not approve a stable hardware-verified release. No approved current/previous/previous-2 release exists. Existing source and architecture are continued, not rebuilt or moved.

## Requested outcome and protected behavior

Preset stability first. Preserve original editing, protocol data, import/export schema compatibility, copyright, licenses and source attribution. Dedicated right grip with insertion line; no whole-row dragging or visible up/down replacement. Double-click names edits inline. The original website and unrelated products were not changed. Shared KJH brand references were read; broader Light/Dark and hardware-inspired redesign is deferred to P1/P3.

## Implemented

- Separate live edits, dirty state, local Library and hardware slots. Imported names become draft names; hardware destination and normalized supported name are selected in Save / Save As.
- Guarded destination transactions for move, rename, duplicate, initialize, save and restore. Complete plans are validated first; all destinations are snapshotted; local backup persistence is confirmed before the first destination write. Each write is reselected and compared with content/name readback. Failures stop subsequent writes, retain intended drafts and identify verified/uncertain slots plus a recovery ID.
- Full preset snapshot serializes all nine blocks, parameter values, BPM, volume, signal order and both footswitch masks. Sync-note indices are preserved. Missing parameters, unavailable models and unrepresentable commands fail before writes.
- Checksummed User-preset archives, batch Library files, last three recovery journals and app-connected setlists. Clear is an initialized bypassed template, never physical slot deletion. Custom IR/NAM binary files are not part of these backups; name matching does not prove binary identity.
- Default-disabled Smart Gain preview. No invented Pocket Control config protocol or extra DSP effects.

## Verification status

| Check | Result | Evidence / limit |
|---|---|---|
| Static analysis | PASS | Flutter analyze lib/test/web: no issues before branding change; repeated for deployment |
| Full local suite | PASS | 909 passed, 2 skipped on macOS / Flutter 3.44.2; repeated after branding change |
| Missing NAM fixture parity/split tests | NOT RUN | Upstream local-only rust/tests/fixtures/ac30_full.nam absent; no native DSP parity claim |
| Failure, cancellation, recovery, checksum and JSON round trip | PASS | Unit and fake-device transaction tests; never Hardware Verified |
| Drag handle, insertion marker, inline rename, manager close reachability | PASS | Widget checks at 1280×800, 960×640, 1440×900, plus inherited responsive suite |
| First real-browser launch, manager Hardware/Library/Recovery views | PASS | Local Web build, disconnected, default 1280×720; controls and close visible |
| Real-browser file chooser → download → re-import | NOT RUN | In-app browser chooser tool timed out; no successful upload/download or persistence inferred |
| Native macOS / Windows, Chrome USB/BLE | NOT RUN | No physical platform/device session tested |
| Save after reconnect or power cycle | NOT RUN | Requires Physical Device Testing |
| Physical reordered slots and interrupted hardware recovery | NOT RUN | Requires Physical Device Testing |
| PWA installed first launch / offline behavior | NOT RUN | P1/P5 gate; manifest alone is insufficient |
| Light theme / additional languages | NOT APPLICABLE | Current inherited UI is dark, English-only; no second mode claimed |
| Authentication / cloud isolation | NOT APPLICABLE | No accounts or cloud preset storage |
| Formal release gate | NOT PASSED | Preview only; hardware, actual browser file flow and install checks remain open |

Golden images were individually reviewed. Intentional changes: independent Pocket Manager branding, right grip and manager entry point. The toggle’s sub-percent raster edge difference was reviewed on macOS; original baselines are preserved in upstream Git history. Linux/Windows pixel parity is not claimed. GitHub Pages adds its own P0 regression and static check before its release build; build-info.json records the exact GitHub source SHA and test-preview status.

## Changed files

Core additions: app/lib/device/preset_session.dart, preset_transaction.dart; model/preset_archive.dart, preset_naming.dart, preset_setlist.dart, slot_move.dart; state/preset_storage.dart, preset_workflows.dart, preset_manager.dart; ui/preset_manager_dialog.dart, slot_exchange_dialog.dart. Existing preset_io, preset_providers, hardware_sync, reconnect, device_service, preset_json, capability gating, rail/drawer, save dialog, top bar and connection controls were updated. Tests cover those boundaries. Metadata, pubspec, generated recorder plugin registration and existing web Pages workflow were updated. Experimental audio/smart_gain files remain disabled WIP. See GitHub commit diff for the complete list.

## Remaining blockers and next work

Use a backed-up Pocket Master 1.3.3 to verify read-only snapshots first, then a disposable destination such as P11. Preserve the original P01–P10 and their external IR/NAM assets. Verify save after reconnect/power-cycle, insert-move range contents and recovery after cable loss. Verify actual Chrome file export/import and installed PWA, then Windows transport behavior. Pocket Control needs a documented or captured configuration adapter and separate tests. No firmware changes are authorized or needed for this preview.

P1 follows only after the core gaps are closed; P2 measures actual audio; P3/P4 build model-specific visuals and effect browsers without adding unsupported controls. No stable release is auto-promoted. Rollback: keep the tested SHA and use a later explicit Git revert/Pages redeploy, preserving local recovery files before any storage reset.


## 1.0.0 update — 2026-11-28

User requested version 1.0.0 by KJH Productions and another GitHub test deployment, then switched the physical device off and chose to perform the hardware tests themselves. This remains a test preview, not an approved correct version.

Implemented / Software Verified: top-left pencil Rename without preset selection; dedicated grip/insertion sorting with explanatory hover; monospace action tips; Save → Manager → connection → right-side gear; file operations inside Manager; loaded-value Option-click reset and direct numeric input; hovered-block Space bypass with typing/modal guards; physical-step setlist routing (app-connected, including an out-of-range start); precise Pocket Master / Smart Box name aliases and Pocket Control/QCT-4 controller recognition with amp-editor protocol rejection; original butler logo, Inter management text, reduced-motion behavior and reachable fixed dialog actions.

The user's screenshot showed `Move stopped before destination writes: Could not verify preset names`. No destination write had begun in that reported attempt. The fix extends/retries read-only name requests and validates the complete response before proceeding. The software regression exercises two absent replies followed by a valid third reply. This is not proof that real USB/BLE reads now succeed. No automatic flash-write retry was added. Readback mismatches now identify the first differing field without relaxing equality.

Latest local test target: complete applicable suite plus focused new interaction, capability and name-retry regressions; production JS/DSP-worker build and static checks. Original two missing-fixture DSP tests remain NOT RUN. Hardware preservation/reconnect/power-cycle/reorder and actual file export/import in Chrome remain Requires Physical Device Testing / real-browser test. Smart Gain and Pocket Control configuration stay disabled/unimplemented. Full Adaptive Hardware UI remains deferred.
