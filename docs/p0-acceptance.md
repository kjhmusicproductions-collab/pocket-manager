# Pocket Manager / ToneDock P0 acceptance — 2026-11-27

Status: P0 software implementation and test preview; physical acceptance remains open. Existing Flutter architecture retained. Active session source remains the existing ToneDock directory from this chat; not migrated, not released. No current/previous/previous-2 approved release exists. Notion Products query returned no matching Pocket/Sonic/Guitar product. KJH workspace index contains no entry for this new product. No existing product or protected website will be edited.

Upstream baseline SonicMaster master 931a68f4ee06263e1eb622ee0fccf9f84d2b9751, MIT. PocketEdit has no explicit license in the inspected tree; use as visual/interaction reference only. WIP additions are local files in outputs/tonedock, now attached to the upstream Git history; the public Pocket Manager test repository records subsequent changes.

Newest intent wins: P0 data stability precedes further Smart Gain/visual expansion; Web-first distribution shares Flutter code. Dedicated right-hand grip and insertion marker are the primary ordering control. Keyboard move may supplement accessibility; do not reintroduce whole-row dragging. Double-click name edits inline. Physical User slots remain 50; software deletion cannot delete physical slots.

Affected surfaces: protocol I/O gating, complete snapshot serialization, save verification, hardware flash transactions, recovery files, preset browser interactions, software library persistence, setlist navigation. Risk: high/data-loss possible; require preflight, backups, explicit destination review, readback and failure recovery before success. Audio and themed panels are deferred WIP. No firmware changes.

Acceptance:
- Export/import preserves supported complete parameter sets, footswitch masks, sync divisions, names and asset dependencies; incomplete/unsupported data fails before writes.
- Save/readback verifies persisted target contents and name; timeout/disconnect never becomes success.
- Reorder shifts the full affected range; all sources backed up before first flash write; cancelled backup writes no flash; interrupted transaction has importable recovery.
- Duplicate/clear/restore use the same guarded batch transaction; full backup covers all 50 User slots and states explicitly whether custom IR/NAM binaries are included.
- Library save/delete/order are local and visibly distinguished from hardware slot writes.
- Software active range wraps/skips and is labeled as requiring the app. Standalone/Pocket Control support follows only documented/captured protocol evidence.
- Actual hardware/reconnect/power-cycle and Pocket Control tests remain NOT RUN until devices are available; synthetic tests never become Hardware Verified.

Verification: targeted pure/unit, transaction fake-device failure/recovery, widget drag/rename/minimum-window, full applicable tests, production web build, git diff --check. Browser fresh-open/first-dialog/minimum/default/restored-size and actual export/import checks. Missing evidence blocks the corresponding release claim. Do not deploy yet.
