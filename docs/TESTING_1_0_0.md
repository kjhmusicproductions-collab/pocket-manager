# Pocket Manager 1.0.0 測試指南

這是 by KJH Productions 的測試版；未標記 Hardware Verified。原始 SonicMaster 授權與貢獻保留在 Credits。測試網址：https://kjhmusicproductions-collab.github.io/pocket-manager/ 。請重新整理，確認頁尾為 1.0.0。

1. 先保留原始音色與外部 IR/NAM 檔案備份，再連接 Pocket Master 1.3.3。確認裝置顯示正確；不要用手動型號覆蓋去控制其他產品。
2. 開啟 Preset Manager：Hardware 提供 current-edits import/export、Library copy、50 User 槽位備份；Library 是本機資料；Recovery 是覆寫前備份。硬體槽位不會因刪除 Library copy 而消失。
3. 在你選定可測試的 User 槽位試 Save / Save As 與左上鉛筆 Rename。一般乾淨 User 槽會先備份、寫入並讀回；已有未儲存修改時，鉛筆先更改 draft name，再由 Save 決定硬體目的槽。確認重連後名稱與參數仍保留。
4. 用右側把手拖動，看到插入線後放開並檢查目的槽；其餘音色會順移。先讀取名稱與完整來源、確認本機備份後才寫入。若名稱讀取失敗，現在會有限重讀；仍失敗時保留完整錯誤與 Recovery，不要把訊息當成成功。
5. Setlist 輸入 1-10，按 Use this setlist。App 保持連線時，從 P10 用本體 Next 應導回 P01；P01 Previous 應導回 P10。這是 App 轉送，可能短暫經過硬體原下一槽，並未改寫離線 firmware 導覽。
6. 滑鼠指向效果器區塊，Space 切換啟用／Bypass；輸入欄位與對話框內不應誤觸。點數字或雙擊旋鈕可輸入，Option/Alt-click 回復載入該音色時的值。更換 model 後不會套用不相干參數的原值。
7. 滑鼠停留在 Save、Manager、齒輪與拖曳把手時應看到簡短 monospace tips。齒輪包含 Backlight、MIDI 與 Device Model 等全域設定。

回報問題時請附操作步驟、USB/Bluetooth、型號/韌體、完整狀態文字與是否有 Recovery ID；不必公開整份私人音色。P01–P10 是使用者的參考音色，本次開發沒有替使用者操作或覆寫這些槽位。

尚未完成：Smart Gain、Pocket Control 設定 adapter、跨全產品線協議、完整硬體風格面板、PWA 安裝實測及正式穩定版驗收。


## UI/workflow preview · 2026-11-28

- TEST 1.0.0 remains pending user approval; V1.0.0 is not promoted.
- Rename now saves the selected sound's name without replaying effect models/parameters. On a spare backed-up User slot, compare Delay Mix and the other parameters before/after rename and reconnect. Do not assume a previously failed rename restored its original tone; retain its Recovery point.
- For 01–10 looping, enter `1-10` in Preset Manager → Setlist, choose **Enable setlist loop**, and keep Pocket Manager connected. **Hide unused slots in browser** is a display filter. The new fallback reads the current physical slot and redirects to the appropriate absolute slot; physical verification is still required and an unwanted slot may briefly sound. With the app disconnected, the pedal retains normal 50-slot navigation.
- The Hardware tab has four icon actions: Import, Export, Backup and Setlist export. Local-only sound saving is in Library. Settings stays at the far right of the toolbar.
- Visual/input checks: new file-concept logo, Barlow, blue connected status, hover tips, pencil Rename, click caret placement, mouse range selection, numeric editing, hover Space bypass, and Option-click restore to the loaded preset value.
- Local verification: 921 tests passed, 2 local-only NAM fixtures skipped; analyze and production JS/DSP-worker build passed. Synthetic Library import → actual browser download → exact field comparison → reimport and reload persistence passed in the local IAB. Hardware and real Chrome/PWA acceptance remain open.

### Glass/footer and workflow test preview

See [UI/workflow evidence](UI_WORKFLOW_TEST_PREVIEW.md#latest-refinement--glass-panels-footer-and-workflow). The final software gate is 933 passing tests / 2 existing fixture skips, clean analysis and JS/DSP-worker production build. This remains TEST 1.0.0.

For the next user device test: verify name-only Rename and reconnect persistence; enable left-side Loop and use the name arrows; lock **Master Volume only**, try App/physical changes, unlock, and reconnect (lock should clear). Physical restoration requires the app connection and may lag. Export now asks Current preset vs Active setlist. Backup gathers all 50 User presets plus the originals you attach into one bundle; it cannot read hardware audio. Inspect missing-original slots and retain the source WAV/NAM/CLO files. No automatic hardware audio restore is claimed. P01–P10 should remain reference tones until the user chooses a backed-up test destination.
