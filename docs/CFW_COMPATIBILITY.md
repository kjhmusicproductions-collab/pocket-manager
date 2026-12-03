# Pocket Master CFW compatibility · TEST 1.0.0 preview

Device reported by the user: Pocket Master CFW 1.1.2. The public CFW manual now covers later 1.1.x revisions, so a listed capability is documentation evidence, **not** proof that this exact device/firmware supports the same wire format. No CFW firmware image or personal preset is included here.

| Capability | Current Pocket Manager behavior | Verification |
| --- | --- | --- |
| Preset selection, connected Setlist redirect and live bypass | Uses only the existing selection and single-module on/off commands; the user's prior Loop/Bypass failure still needs a new 1.1.2 check | Software Verified; physical CFW test required |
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

The existing Setlist redirect runs while the browser remains connected and can briefly pass through P11 before returning to P01. CFW native preset ordering does not document a circular 01–10 range. Making it independent of the browser or writing a Smart Gain algorithm into the pedal requires firmware support and a verified protocol/source build. The app does not flash or patch firmware. On iPhone/iPad, standard Safari/Chrome do not expose the required browser Bluetooth API in the supported route; the CFW manual identifies Bluefy for BLE. USB WET capture and Bluetooth availability still need physical tests on each platform.

Sources: [CFW manual](https://pocketmaster-cfw.guitar-training-generator.com/manual/), [CFW MIDI recipes](https://pocketmaster-cfw.guitar-training-generator.com/midi/recipes/), [TONE3000 API](https://www.tone3000.com/api), [Chrome Web Bluetooth](https://developer.chrome.com/docs/capabilities/bluetooth).
