# Hardware compatibility — Pocket Manager test preview

Evidence: SonicMaster command data at upstream `931a68f4`, and official SONICAKE product/manual pages. This is a software capability matrix, not firmware 1.3.3 certification. No connected device has been written or measured in this session.

| Product | Editor status | Physical verification |
|---|---|---|
| Pocket Master | Explicit model allow-list and existing protocol implementation | Requires Physical Device Testing, including firmware 1.3.3 |
| Smart Box | Existing full command-library implementation | Requires Physical Device Testing |
| Pocket Control | No configuration protocol adapter; editor commands rejected for this target | Not implemented; official PC/CC support is not proof of configuration read/write |
| Matribox / II / II Pro | Distinct product family; no compatible protocol adapter established | Not implemented; rejected instead of assuming compatibility |
| Other SONICAKE products | No validated adapter | Not implemented; do not select a manual Pocket Master override for another device |

## FX block assignment from current schema

| Block | Pocket Master effect models | Smart Box effect models |
|---|---|---|
| FX1 | 101 COMP 1, 102 COMP 2, 103 Touch Wah, 104 Auto Wah, 105 Boost, 106 A-Chorus, 107 B-Chorus, 108 Flanger, 109 Phaser, 110 Vibe, 111 Vibrato, 112 Tremolo, 113 Sine Trem, 114 Bias Trem, 115 AC G | 101 COMP 1, 102 COMP 2, 103 Touch Wah, 104 Auto Wah, 105 Boost, 106 A-Chorus, 107 B-Chorus, 108 Flanger, 109 Phaser, 110 Vibe, 111 Vibrato, 112 Tremolo, 113 Sine Trem, 114 Bias Trem, 115 AC G, 119 Fullchor, 120 Phaser ST, 121 Crystal Chorus, 122 C-Wah, 123 Whirlcho, 124 Jet, 125 Flanser, 126 Phaser M, 127 Vibrato ST, 601 BBD Phaser, 602 Lofi Vibrato, 603 Flanger ST |
| FX2 | 101 COMP 1, 102 COMP 2, 103 Touch Wah, 104 Auto Wah, 105 Boost, 106 A-Chorus, 107 B-Chorus, 108 Flanger, 109 Phaser, 110 Vibe, 111 Vibrato, 112 Tremolo, 113 Sine Trem, 114 Bias Trem, 116 Octave, 117 Pitch, 118 Detune | 101 COMP 1, 102 COMP 2, 103 Touch Wah, 104 Auto Wah, 105 Boost, 106 A-Chorus, 107 B-Chorus, 108 Flanger, 109 Phaser, 110 Vibe, 111 Vibrato, 112 Tremolo, 113 Sine Trem, 114 Bias Trem, 116 Octave, 117 Pitch, 118 Detune, 119 Fullchor, 120 Phaser ST, 121 Crystal Chorus, 122 C-Wah, 123 Whirlcho, 124 Jet, 125 Flanser, 126 Phaser M, 127 Vibrato ST, 601 BBD Phaser, 602 Lofi Vibrato, 603 Flanger ST |
| DLY | 701 Pure, 702 Slap, 703 Warm, 704 Mag, 705 Tube, 706 Reverse, 707 Analog, 708 Sweep, 709 Ping Pong | 701 Pure, 702 Slap, 703 Warm, 704 Mag, 705 Tube, 706 Reverse, 707 Analog, 708 Sweep, 709 Ping Pong, 710 Flash, 711 Damage, 712 Flutter, 713 Glost, 714 Dark, 715 Shiny, 716 Echo |
| RVB | 801 Air, 802 Room, 803 Hall, 804 Church, 805 Plate 1, 806 Plate 2, 807 Spring, 808 Light, 809 Ocean, 810 Dream | 801 Air, 802 Room, 803 Hall, 804 Church, 805 Plate 1, 806 Plate 2, 807 Spring, 808 Light, 809 Ocean, 810 Dream |

Delay and reverb are independent DLY/RVB blocks. FX1/FX2 selectors only expose their actual command assignments; they cannot load arbitrary delay/reverb algorithms. The captured chain-order command table restricts valid orderings; the app does not synthesize extra DSP blocks. The shared FX1/FX2 models can appear in each block in the software schema; simultaneous real-hardware combinations and DSP limits remain unverified. No firmware-specific expansion is claimed.

## Pocket Control and standalone setlists

The official Pocket Control manual documents four switches, PC/CC/Note messages, up to 16 messages per switch, and USB host operation. It does not establish a configuration SysEx protocol compatible with Pocket Master. No arbitrary config commands are sent. A range-limited standalone next/previous sequence has not been demonstrated. The implemented setlist remains app-connected only. Physical +1/-1 preset notifications are redirected within the setlist while connected, including when starting outside it. The original next slot may be audible briefly; standalone behavior remains unchanged.

## Smart Gain boundary

Pocket Master USB audio is a possible capture path; processed audio routing and re-amping must be checked on the device/OS. MIDI parameter values are not audio and are not used to infer LUFS. Experimental PCM analysis exists behind a disabled preview flag. No reference audio was recorded from the user’s P01–P10. Noise-gate automation, headroom calibration and volume compensation remain deferred.

## Primary references

- [SonicMaster source and MIT license](https://github.com/Skyggedans/SonicMaster)
- [Pocket Master](https://www.sonicake.com/products/pocket-master)
- [Smart Box](https://www.sonicake.com/products/smart-box)
- [Pocket Control](https://www.sonicake.com/products/pocket-control)
- [Pocket Control official manual](https://cdn.shopify.com/s/files/1/0100/1950/4185/files/QCT-4_Online_Manual_EN_Firmware_V1.0.0_260121.pdf?v=1773709970)
- [Matribox](https://www.sonicake.com/products/matribox), [Matribox II](https://www.sonicake.com/products/matribox-ii), [Matribox II Pro](https://www.sonicake.com/products/matribox-ii-pro)
