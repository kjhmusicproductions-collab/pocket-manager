import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/model/slot_move.dart';
import 'package:sonicmaster/model/smart_gain.dart';

Uint8List tone(
  double amplitude, {
  int channels = 1,
  int rate = 48000,
  int seconds = 4,
}) {
  final out = ByteData(rate * seconds * channels * 2);
  for (var i = 0; i < rate * seconds; i++) {
    final value = (amplitude * math.sin(2 * math.pi * 1000 * i / rate) * 32767)
        .round();
    for (var c = 0; c < channels; c++) {
      out.setInt16((i * channels + c) * 2, value, Endian.little);
    }
  }
  return out.buffer.asUint8List();
}

void main() {
  test(
    'calibration derives volume from both takes and limits boosts by peak headroom',
    () {
      const first = LoudnessMeasurement(
        lufs: -27,
        rmsDbfs: -28,
        samplePeakDbfs: -10,
        seconds: 8,
      );
      const second = LoudnessMeasurement(
        lufs: -30,
        rmsDbfs: -31,
        samplePeakDbfs: -13,
        seconds: 8,
      );
      final slope = measuredVolumeSlope(
        baseline: first,
        baselineVolume: 60,
        calibration: second,
        calibrationVolume: 50,
      );
      expect(slope, closeTo(0.3, 0.001));
      expect(
        matchedPresetVolume(
          volume: 50,
          audio: second,
          targetLufs: -28.1,
          slope: slope,
          measuredSpan: 10,
        ),
        56,
      );
      const nearClip = LoudnessMeasurement(
        lufs: -30,
        rmsDbfs: -31,
        samplePeakDbfs: -4,
        seconds: 8,
      );
      expect(
        matchedPresetVolume(
          volume: 50,
          audio: nearClip,
          targetLufs: -26,
          slope: slope,
          measuredSpan: 10,
        ),
        53,
      );
      expect(
        () => measuredVolumeSlope(
          baseline: second,
          baselineVolume: 60,
          calibration: first,
          calibrationVolume: 50,
        ),
        throwsStateError,
      );
    },
  );

  test(
    'CFW asset banks are documented but stock upload packets stay blocked',
    () {
      expect(documentedUserAssetSlots(FirmwareProfile.stock133), 5);
      expect(documentedUserAssetSlots(FirmwareProfile.pocketMasterCfw), 10);
      expect(canWriteStockAssetSlots(FirmwareProfile.stock133), isTrue);
      expect(canWriteStockAssetSlots(FirmwareProfile.pocketMasterCfw), isFalse);
      expect(canWriteStockAssetSlots(FirmwareProfile.unconfirmed), isFalse);
    },
  );
  test('Smart Gain advice uses LUFS, clamps boost and keeps peak headroom', () {
    const quiet = LoudnessMeasurement(
      lufs: -25,
      rmsDbfs: -27,
      samplePeakDbfs: -12,
      seconds: 8,
    );
    final advice = adviseGain(targetLufs: -21, measured: quiet);
    expect(advice.requestedDb, 4);
    expect(advice.recommendedDb, 4);
    expect(advice.peakLimited, isFalse);

    const nearPeak = LoudnessMeasurement(
      lufs: -25,
      rmsDbfs: -27,
      samplePeakDbfs: -4,
      seconds: 8,
    );
    final limited = adviseGain(targetLufs: -19, measured: nearPeak);
    expect(limited.recommendedDb, 1);
    expect(limited.peakLimited, isTrue);
    expect(
      () => adviseGain(
        targetLufs: -20,
        measured: const LoudnessMeasurement(
          lufs: null,
          rmsDbfs: -100,
          samplePeakDbfs: -100,
          seconds: 8,
        ),
      ),
      throwsStateError,
    );
  });
  test('插入移動會順移中間槽位，不會只交換兩列', () {
    expect(planSlotMove(5, 1), {2: 5, 3: 2, 4: 3, 5: 4});
    expect(planSlotMove(2, 5), {5: 2, 2: 3, 3: 4, 4: 5});
    expect(planSlotMove(1, 0), isEmpty);
    expect(planSlotMove(3, 3), isEmpty);
    expect(planSlotMove(50, 0).length, 50);
  });
  test('隱藏其他槽位時只移動可見 User 槽，空隙保持原音色', () {
    expect(planVisibleSlotMove(1, 7, [1, 3, 7]), {1: 3, 3: 7, 7: 1});
    expect(planVisibleSlotMove(1, 6, [1, 3, 7]), {1: 3, 3: 1});
    expect(planVisibleSlotMove(7, 0, [1, 3, 7]), {1: 7, 3: 1, 7: 3});
    expect(planVisibleSlotMove(1, 1, [1, 3, 7]), isEmpty);
    expect(planVisibleSlotMove(1, 50, [1, 3, 7]), {1: 3, 3: 7, 7: 1});
    expect(() => planVisibleSlotMove(2, 7, [1, 3, 7]), throwsRangeError);
  });
  test('BS.1770 的 1 kHz mono -23 dBFS sine 約為 -26 LUFS', () {
    final m = measurePcm16(
      tone(math.pow(10, -23 / 20).toDouble()),
      channels: 1,
    );
    expect(m.lufs, closeTo(-26.0, 0.15));
    expect(m.rmsDbfs, closeTo(-26.01, 0.02));
    expect(m.samplePeakDbfs, closeTo(-23, 0.02));
  });
  test('雙聲道相同訊號比單聲道增加 3.01 LU，振幅加倍增加 6.02 LU', () {
    final mono = measurePcm16(tone(0.05), channels: 1);
    final stereo = measurePcm16(tone(0.05, channels: 2));
    final loud = measurePcm16(tone(0.1), channels: 1);
    expect(stereo.lufs! - mono.lufs!, closeTo(3.0103, 0.01));
    expect(loud.lufs! - mono.lufs!, closeTo(6.0206, 0.01));
  });
  test('靜音不產生假響度，也不能用來抬升 preset 音量', () {
    final m = measurePcm16(Uint8List(48000 * 2 * 2));
    expect(m.lufs, isNull);
    expect(
      () => nextMeasuredVolume(
        currentVolume: 50,
        currentLufs: double.negativeInfinity,
        targetLufs: -20,
        samplePeakDbfs: -100,
      ),
      throwsStateError,
    );
  });
  test('參考值取 P01–P10 的中位數並要求全部十個實測', () {
    final refs = {
      for (var i = 1; i <= 10; i++)
        i: LoudnessMeasurement(
          lufs: -30 + i.toDouble(),
          rmsDbfs: -30,
          samplePeakDbfs: -10,
          seconds: 10,
        ),
    };
    expect(referenceMedian(refs), -24.5);
    refs.remove(10);
    expect(() => referenceMedian(refs), throwsStateError);
  });
  test('音量小步閉環並保留峰值餘裕', () {
    expect(
      nextMeasuredVolume(
        currentVolume: 60,
        currentLufs: -24,
        targetLufs: -20,
        samplePeakDbfs: -10,
      ),
      61,
    );
    expect(
      nextMeasuredVolume(
        currentVolume: 60,
        currentLufs: -24,
        targetLufs: -20,
        samplePeakDbfs: -1,
      ),
      60,
    );
    expect(
      nextMeasuredVolume(
        currentVolume: 60,
        currentLufs: -18,
        targetLufs: -24,
        samplePeakDbfs: -10,
        measuredDbPerUnit: 0.5,
      ),
      57,
    );
  });
}
