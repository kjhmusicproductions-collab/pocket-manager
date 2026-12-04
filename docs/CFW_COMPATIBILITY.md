# Pocket Master CFW compatibility · TEST 1.0.0 preview

Device reported by the user on 2026-12-04: Pocket Master standard CFW 1.1.5 (upgraded from 1.1.2). The public manual also labels standard CFW 1.1.5 stable. A separate NAM CFW 1.0 runs its audio engine at 48 kHz; it is a different firmware and removes Drive, FX1, FX2 and most existing effects. A listed capability is documentation evidence, **not** proof that this exact device/firmware supports the same wire format. No CFW firmware image or personal preset is included here. Pocket Manager recognizes an explicit `CFW x.y.z` marker if one appears in a readback; the existing stock base version or shared USB/BLE name alone cannot establish CFW 1.1.5. The app offers a separately labeled, persisted user confirmation for the version shown in Settings → About; actual automatic detection on this device requires its readback for validation.

| Capability | Current Pocket Manager behavior | Verification |
| --- | --- | --- |
| Preset selection, connected Setlist redirect and live bypass | Uses only the existing selection and single-module on/off commands; the user's prior Loop/Bypass failure still needs a new 1.1.5 check | Software Verified; physical CFW test required |
| Complete Save, Rename, Reorder, Restore, effect/parameter edit | Paused on CFW because the stock decoder omits scenes, extra models and settings | CFW protocol research required |
| 10 IR + 10 Clone media slots | Displayed as a CFW capability; stock five-slot upload/rename/clear packets are blocked before transport | Documentation only; CFW bank read/write requires physical capture and round-trip proof |
| TONE3000 | Opens its site for manual WAV/NAM discovery/download, then directs the user to the CFW editor while Pocket Manager is disconnected | Software Verified for links; download/upload remains external |
| iPhone/iPad BLE | Device picker explains the CFW manual's Bluefy route. Feature detection still decides whether the browser exposes Bluetooth. | Requires physical iOS/iPadOS test |
| Smart Gain | Captures processed USB audio, computes P01–P10 median LUFS and a peak-limited dB suggestion; CFW has no automatic preset or gate write | Unit/UI verified; real audio and device routing unverified |
| Standalone Setlist loop / Smart Gain | No CFW command or setting found that installs either behavior into the pedal | Hardware/Firmware support unverified; app cannot provide standalone behavior |

## Safe path for CFW media

CFW 1.1 documents the larger banks and a backup that contains its own data and compressed media. Pocket Manager does not interpret or reproduce that backup. Download original IR/NAM files separately, make a full CFW-editor backup, disconnect Pocket Manager, then use the CFW editor to manage media. A public TONE3000 in-app download integration would need a registered OAuth PKCE client and a verified consent/download flow; no client ID or private token is embedded here.

## Smart Gain measurement contract

Select the **processed USB WET input**, keep output routing, master level and audio interface gain fixed, turn backing tracks off, and play the same phrase for each P01–P10 reference and the patch under test. The app uses gated K-weighted LUFS, RMS and sample peak. It recommends at most ±6 dB and reserves 3 dB of sample-peak headroom for increases. A manually played phrase can vary, so the recommendation must be remeasured after applying it in a complete firmware editor. A parameter value is not inferred from LUFS. Noise gate stays untouched: gate threshold requires a separate, repeatable muted-string noise measurement. There is no claim of true-peak or automatic hardware normalization.

## Standalone and mobile feasibility

The existing Setlist redirect runs while the browser remains connected and can briefly pass through P11 before returning to P01. Hide unused slots changes only the app display. The standard CFW 1.1.5 manual documents persistent preset **order**, but no circular 01–10 **range**; its MIDI Custom map can assign preset next/previous but does not document a wrap boundary. A true standalone range must be implemented inside firmware's physical button, encoder and MIDI next/previous paths, persist start/end/skip settings, and be read back and backed up by the editor. Without that verified firmware change, a separate programmable MIDI controller with its own state could send direct preset numbers, but that would be a controller feature, not a setting stored in Pocket Master. The app does not flash or patch firmware. On iPhone/iPad, standard Safari/Chrome do not expose the required browser Bluetooth API in the supported route; the CFW manual identifies Bluefy for BLE. USB WET capture and Bluetooth availability still need physical tests on each platform.

Sources: [CFW manual](https://pocketmaster-cfw.guitar-training-generator.com/manual/), [CFW Custom MIDI map](https://pocketmaster-cfw.guitar-training-generator.com/midi/custom/), [NAM CFW manual](https://pocketmaster-cfw.guitar-training-generator.com/namcfw/manual/), [TONE3000 API](https://www.tone3000.com/api), [Chrome Web Bluetooth](https://developer.chrome.com/docs/capabilities/bluetooth).

## Build 9 display adaptation

The public CFW editor metadata was compared on 2026-12-04. Fourteen additional identifiers (Float, Shake, two cabinets and IR/Clone slots 6–10) are recognized only under the CFW profile. This is a display-only overlay: it preserves the stock command and parameter tables and adds no selection or upload command. New cards use the existing physical module hue and a CFW label; these colors are category cues, not a verified reproduction of each firmware screen theme. Existing stock mode is unchanged.

Provenance for identifier facts: [effect names](https://pocketmaster-cfw.guitar-training-generator.com/app/assets/assets/data/effect_library.json), [readback signatures](https://pocketmaster-cfw.guitar-training-generator.com/app/assets/assets/data/effect_signatures.json). These are public editor metadata, not physical-device evidence. Only the minimal names and signatures were recorded; no firmware, images, parameter implementation or downloaded executable code was imported.
