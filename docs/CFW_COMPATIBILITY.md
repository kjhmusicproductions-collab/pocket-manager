# Pocket Master CFW compatibility · Pocket Manager V1.0.0

Device reported by the user on 2026-12-04: Pocket Master standard CFW 1.1.5 (upgraded from 1.1.2). The public manual also labels standard CFW 1.1.5 stable. A separate NAM CFW 1.0 runs its audio engine at 48 kHz; it is a different firmware and removes Drive, FX1, FX2 and most existing effects. A listed capability is documentation evidence, **not** proof that this exact device/firmware supports the same wire format. No CFW firmware image or personal preset is included here. Pocket Manager queries the pedal's `12 2A` firmware reply on connection and through Settings → Check. An explicit `CFW x.y.z` marker in the global readback is a fallback; the existing stock base version or shared USB/BLE name alone cannot establish CFW 1.1.5. The app offers a separately labeled, persisted user confirmation for the version shown in Settings → About; actual automatic detection on this device requires its readback for validation.

| Capability | Current Pocket Manager behavior | Verification |
| --- | --- | --- |
| Preset selection, connected Setlist redirect and live bypass | Uses only the existing selection and single-module on/off commands; the user's prior Loop/Bypass failure still needs a new 1.1.5 check | Software Verified; physical CFW test required |
| Live effect and parameter edits | CFW 1.1.5 only. Shared effect controls, extra model selection, preset volume, BPM and amp mode use the CFW editor's wire commands. Knobs need decoded values. | Software Verified; physical CFW test required |
| Save current User slot | CFW native save commits its own edit buffer, with a local backup and separate flash and Scene readback | Software Verified; power-cycle test required |
| Save As, Reorder, Restore in Pocket Manager | Paused on CFW while the full slot workflows are being validated | CFW protocol research required |
| 10 IR + 10 Clone media slots | Preset Manager reads both ten-slot banks and supports WAV, NAM, CLO upload and hardware rename. Local originals can be imported or exported separately | Software verified against simulated SysEx; physical CFW 1.1.5 test required |
| TONE3000 | Opens its site for manual discovery/download. Choose the downloaded file in Pocket Manager to upload it to a pedal slot | Manual discovery; physical upload verification pending |
| iPhone/iPad BLE | Device picker explains the CFW manual's Bluefy route. Feature detection still decides whether the browser exposes Bluetooth. | Requires physical iOS/iPadOS test |
| Smart Gain | Compares processed USB audio with one reference or a typed LUFS target, suggests a calibrated Preset Volume, and verifies a user-approved live change by readback | Software verified; physical recording and CFW write pending |
| Performance controls | CFW Stock MIDI map opt-in per connection. Settings and the preset picker send Preset/Stomp/Scene mode commands; the picker also sends Base, Scene 1, Scene 2, FS1 and FS2 | Commands are sent without confirmed mode/scene readback. Physical testing pending. |
| Standalone Setlist loop / Smart Gain | No CFW command or setting found that installs either behavior into the pedal | Hardware/Firmware support unverified; app cannot provide standalone behavior |

## Saving CFW 1.1.5

Use Settings → Check to read the pedal version. The probe accepts the CFW version alone or with the stock base prefix. If the pedal reports CFW 1.1.5 in its own About screen and the editor gets no version reply, use Settings → CFW → Use CFW 1.1.5. A detected CFW reply or an active CFW 1.1.5 confirmation keeps the connected pedal on the CFW editing path.

Save is limited to the current User slot. The app reads the original flash record and Scene data, selects Base, and creates a one-slot CFW recovery file before issuing the native Save. It checks the name, binary Base settings and Stomp assignments from flash. Reloading the same slot confirms both Scenes including on/off overrides. Changed effect models with Scene parameters are blocked because CFW can remove stale Scene values. Factory slots and cross-slot writes remain outside this workflow.

The last three CFW recovery files are available in **Preset Manager → Recovery** for download. The recovery file carries the original preset record and Scene section. It can be opened in the CFW editor; real restore and power-cycle checks are pending. Native wire commands were checked against the [CFW editor](https://pocketmaster-cfw.guitar-training-generator.com/app/) and the [CFW manual](https://pocketmaster-cfw.guitar-training-generator.com/manual/).

## Safe path for CFW media

In **Preset Manager → IR & Clone slots**, select a bank to read the names and occupancy of its ten hardware slots. For CFW 1.1.5, the connection must either report the firmware version or use the saved 1.1.5 confirmation in Settings. Choose a slot to upload a file or rename an occupied slot. The app checks the slot again before writing and reports success only after reading the expected name and occupied state. Name readback confirms the target slot and name, not the identity of the stored audio bytes. Local WAV/NAM/CLO originals are kept separately. Full CFW backup and audio extraction from the pedal are outside this integration.

The media manager uses side-by-side IR and Clone banks on wider screens and stacked disclosures on narrow screens. A fresh bank read also updates the corresponding model names in the editor. Clone uploads identify Full Rig, Amp, Pedal or Pedal + Amp from explicit [NAM file metadata](https://neural-amp-modeler.readthedocs.io/en/latest/model-file.html). CLO files and untagged captures show unknown; IR remains user-controlled.

The upload offers the converter/file’s original gain or −8 dB, with +3/+6 dB relative boost available in the lower-level profile. Only the two CLO output poles and resulting checksum change; the original file stays intact. This is separate from the CFW editor's optional stock-amp matching and Pocket Manager's measured preset Smart Gain workflow.

For the first physical check, use USB and an empty IR and Clone slot, including a slot above 5. Read names, upload WAV and NAM/CLO, rename with more than 15 characters, reconnect, and confirm the saved names and audition the loaded sounds. If a write is interrupted, refresh the hardware bank before retrying or renaming a staged upload. Never assume a timeout means the slot is unchanged.

Wire facts were cross-checked with the [public CFW editor](https://pocketmaster-cfw.guitar-training-generator.com/app/) and its MIT-licensed CFW additions. Status and names are read with `12 28` / `12 29`. Upload and rename use CFW slot addresses rather than the stock encoder. The implementation reuses Pocket Manager's existing MIDI framing, WAV conversion and NAM conversion. No firmware or upstream compiled app code is included.

## Smart Gain measurement contract

Select the **processed USB WET input**, keep output routing, master level and audio interface gain fixed, turn backing tracks off, and measure one reference or enter a target. Use the same performance or a re-amped DI for each subsequent patch. The app uses gated K-weighted LUFS, RMS and sample peak. It recommends at most ±6 dB and reserves 3 dB of sample-peak headroom for increases. A second take at a different preset volume calibrates the conversion from measured dB to the device level. Nearby preset levels can reuse the calibration in the same session. Audition and remeasure after applying, then save with the appropriate firmware editor. Noise gate stays untouched: gate threshold requires a separate, repeatable muted-string noise measurement. There is no claim of true-peak or automatic hardware normalization.

## Standalone and mobile feasibility

The existing Setlist redirect runs while the browser remains connected and can briefly pass through P11 before returning to P01. Hide unused slots changes only the app display. The standard CFW 1.1.5 manual documents persistent preset **order**, but no circular 01–10 **range**; its MIDI Custom map can assign preset next/previous but does not document a wrap boundary. A true standalone range must be implemented inside firmware's physical button, encoder and MIDI next/previous paths, persist start/end/skip settings, and be read back and backed up by the editor. Without that verified firmware change, a separate programmable MIDI controller with its own state could send direct preset numbers, but that would be a controller feature, not a setting stored in Pocket Master. The app does not flash or patch firmware. On iPhone/iPad, standard Safari/Chrome do not expose the required browser Bluetooth API in the supported route; the CFW manual identifies Bluefy for BLE. USB WET capture and Bluetooth availability still need physical tests on each platform.

Sources: [CFW manual](https://pocketmaster-cfw.guitar-training-generator.com/manual/), [CFW Custom MIDI map](https://pocketmaster-cfw.guitar-training-generator.com/midi/custom/), [NAM CFW manual](https://pocketmaster-cfw.guitar-training-generator.com/namcfw/manual/), [TONE3000 API](https://www.tone3000.com/api), [Chrome Web Bluetooth](https://developer.chrome.com/docs/capabilities/bluetooth).

## CFW model coverage

The public CFW editor metadata was compared on 2026-12-04. Fourteen additional identifiers (Float, Shake, two cabinets and IR/Clone slots 6–10) are recognized only under the CFW profile. The original display overlay preserved stock command and parameter tables. The CFW 1.1.5 preview adds 14 selectors and seven parameter-command corrections from the [public CFW command table](https://pocketmaster-cfw.guitar-training-generator.com/app/assets/assets/data/command_library.json). The confirmed CFW 1.1.5 Pocket Master menu exposes the Smart Box amps, Bass 4x10, nine delays and the FX1/FX2 modulations including C-Wah documented as wire-compatible with Smart Box. IR slots 6–10, Clone slots 6–10, Float and Shake expose parameters that match existing schemas in the public data. Mark 2x10 and Ampg 4x10 stay recognizable on readback but are outside the Pocket Master manual's factory selection list. Physical selection and tone parity remain pending for these models.

Provenance for identifier facts: [effect names](https://pocketmaster-cfw.guitar-training-generator.com/app/assets/assets/data/effect_library.json), [readback signatures](https://pocketmaster-cfw.guitar-training-generator.com/app/assets/assets/data/effect_signatures.json). These are public editor metadata, not physical-device evidence. Only the minimal names and signatures were recorded; no firmware, images, parameter implementation or downloaded executable code was imported.

### Studio effects in the CFW 1.1.5 preview

On a confirmed 1.1.5 Pocket Master, EQ → **Studio EQ**, DLY → **Studio Delay** and RVB → **Studio Verb** use the CFW effect selector and float parameter writes. Their controls edit Base. Studio Delay reads the pedal again when Sync switches Time between milliseconds and note divisions.

Use Save to write the current User slot. Pocket Manager checks the Studio models and values against Base, backs up the stored preset, and verifies flash and Scenes after reloading. If the block already has a Scene assignment, Pocket Manager blocks switching to or from its Studio model so that the existing Scene can be preserved. Base parameters of an already-selected Studio model remain editable. Stock firmware keeps its own model list.

Schemas and wire codes are based on the public [CFW EQ catalog](https://pocketmaster-cfw.guitar-training-generator.com/app/assets/assets/data/cfw_eq_models.json) and [CFW FX catalog](https://pocketmaster-cfw.guitar-training-generator.com/app/assets/assets/data/cfw_fx_models.json). Simulated round-trip coverage includes fractional EQ gain, Delay time, Verb decay, and both Scenes. Physical audition, flash persistence after power-off, and USB/BLE timing still need a pedal.
