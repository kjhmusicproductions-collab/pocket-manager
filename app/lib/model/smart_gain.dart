import 'dart:math' as math;
import 'dart:typed_data';

class LoudnessMeasurement {
  const LoudnessMeasurement({
    required this.lufs,
    required this.rmsDbfs,
    required this.samplePeakDbfs,
    required this.seconds,
  });
  final double? lufs;
  final double rmsDbfs;
  // 保留取樣峰值的正確單位，不把它冒充 oversampled true peak。
  final double samplePeakDbfs;
  final double seconds;
  Map<String, dynamic> toJson() => {
    'integratedLufs': lufs,
    'rmsDbfs': rmsDbfs,
    'samplePeakDbfs': samplePeakDbfs,
    'seconds': seconds,
  };
}

class _Biquad {
  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);
  final double b0, b1, b2, a1, a2;
  double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
  double sample(double x) {
    final y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = y;
    return y;
  }
}

/// BS.1770 K-weighting + 400 ms / 75% overlap，絕對 -70 LUFS、相對 -10 LU gate。
/// 目前只接受 mono/stereo，避免把未指定聲道配置的多聲道檔套錯權重。
LoudnessMeasurement measurePcm16(
  Uint8List pcm, {
  int sampleRate = 48000,
  int channels = 2,
}) {
  if ((channels != 1 && channels != 2) ||
      sampleRate < 8000 ||
      sampleRate > 192000 ||
      pcm.length % (2 * channels) != 0) {
    throw const FormatException('Expected complete mono/stereo PCM16 frames');
  }
  final frames = pcm.length ~/ (2 * channels);
  final hop = (sampleRate * 0.1).round();
  if (frames < hop * 4) throw const FormatException('Record at least 400 ms');
  final filters = List.generate(channels, (_) {
    final k1 = math.tan(math.pi * 1681.974450955533 / sampleRate);
    final vh = math.pow(10, 3.999843853973347 / 20).toDouble();
    final vb = math.pow(vh, 0.4996667741545416).toDouble();
    final d1 = 1 + k1 / 0.7071752369554196 + k1 * k1;
    final shelf = _Biquad(
      (vh + vb * k1 / 0.7071752369554196 + k1 * k1) / d1,
      2 * (k1 * k1 - vh) / d1,
      (vh - vb * k1 / 0.7071752369554196 + k1 * k1) / d1,
      2 * (k1 * k1 - 1) / d1,
      (1 - k1 / 0.7071752369554196 + k1 * k1) / d1,
    );
    final k2 = math.tan(math.pi * 38.13547087602444 / sampleRate);
    final d2 = 1 + k2 / 0.5003270373238773 + k2 * k2;
    return [
      shelf,
      _Biquad(
        1,
        -2,
        1,
        2 * (k2 * k2 - 1) / d2,
        (1 - k2 / 0.5003270373238773 + k2 * k2) / d2,
      ),
    ];
  });
  final input = ByteData.sublistView(pcm);
  final energies = <double>[];
  var sumRaw = 0.0, peak = 0.0, energy = 0.0;
  for (var frame = 0; frame < frames; frame++) {
    for (var channel = 0; channel < channels; channel++) {
      final x =
          input.getInt16((frame * channels + channel) * 2, Endian.little) /
          32768.0;
      sumRaw += x * x;
      peak = math.max(peak, x.abs());
      final y = filters[channel][1].sample(filters[channel][0].sample(x));
      energy += y * y;
    }
    if ((frame + 1) % hop == 0) {
      energies.add(energy / hop);
      energy = 0;
    }
  }
  double db(double value) =>
      value <= 0 ? double.negativeInfinity : 10 * math.log(value) / math.ln10;
  final windows = <double>[];
  for (var i = 0; i + 3 < energies.length; i++) {
    final z =
        (energies[i] + energies[i + 1] + energies[i + 2] + energies[i + 3]) / 4;
    if (-0.691 + db(z) >= -70) windows.add(z);
  }
  double? integrated;
  if (windows.isNotEmpty) {
    final relativeEnergy =
        windows.reduce((a, b) => a + b) / windows.length / 10;
    final gated = windows.where((e) => e >= relativeEnergy).toList();
    if (gated.isNotEmpty) {
      integrated = -0.691 + db(gated.reduce((a, b) => a + b) / gated.length);
    }
  }
  return LoudnessMeasurement(
    lufs: integrated,
    rmsDbfs: db(sumRaw / (frames * channels)),
    samplePeakDbfs: db(peak * peak),
    seconds: frames / sampleRate,
  );
}

/// 音檔與即時錄音共用同一個計量器；RIFF chunk 可有 metadata 與奇數 padding。
LoudnessMeasurement measureWav(Uint8List wav) {
  final bytes = ByteData.sublistView(wav);
  String tag(int start) => String.fromCharCodes(wav.sublist(start, start + 4));
  if (wav.length < 44 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const FormatException('Use a PCM16 WAV recording');
  }
  int? rate, channels, bits, format, blockAlign;
  Uint8List? pcm;
  for (var offset = 12; offset + 8 <= wav.length;) {
    final length = bytes.getUint32(offset + 4, Endian.little);
    final start = offset + 8;
    if (start + length > wav.length) {
      throw const FormatException('Truncated WAV');
    }
    if (tag(offset) == 'fmt ' && length >= 16) {
      format = bytes.getUint16(start, Endian.little);
      channels = bytes.getUint16(start + 2, Endian.little);
      rate = bytes.getUint32(start + 4, Endian.little);
      blockAlign = bytes.getUint16(start + 12, Endian.little);
      bits = bytes.getUint16(start + 14, Endian.little);
    }
    if (tag(offset) == 'data') {
      pcm = Uint8List.sublistView(wav, start, start + length);
    }
    offset = start + length + (length % 2);
  }
  if (pcm == null ||
      rate == null ||
      channels == null ||
      bits != 16 ||
      format != 1 ||
      blockAlign != channels * 2) {
    throw const FormatException(
      'Use mono/stereo 16-bit PCM WAV (no float/compressed audio)',
    );
  }
  return measurePcm16(pcm, sampleRate: rate, channels: channels);
}

double referenceMedian(Map<int, LoudnessMeasurement> references) {
  if (!List.generate(10, (i) => i + 1).every(references.containsKey)) {
    throw StateError('Measure P01–P10 first');
  }
  final values = [
    for (var slot = 1; slot <= 10; slot++) references[slot]!.lufs,
  ];
  if (values.any((e) => e == null || !e.isFinite)) {
    throw StateError('Reference recording contains silence');
  }
  final sorted = values.cast<double>()..sort();
  return (sorted[4] + sorted[5]) / 2;
}

/// A measured recommendation in dB, never a guess at the device's 0–100
/// preset-volume scale. The user can apply it in a complete firmware editor
/// and measure again. Reserve 3 dB of sample-peak headroom.
class SmartGainAdvice {
  const SmartGainAdvice({
    required this.targetLufs,
    required this.measuredLufs,
    required this.requestedDb,
    required this.recommendedDb,
    required this.peakLimited,
  });
  final double targetLufs;
  final double measuredLufs;
  final double requestedDb;
  final double recommendedDb;
  final bool peakLimited;
}

SmartGainAdvice adviseGain({
  required double targetLufs,
  required LoudnessMeasurement measured,
}) {
  final loudness = measured.lufs;
  if (loudness == null ||
      !loudness.isFinite ||
      !targetLufs.isFinite ||
      !measured.samplePeakDbfs.isFinite ||
      measured.seconds < 2) {
    throw StateError('A usable wet-audio measurement is required');
  }
  final requested = targetLufs - loudness;
  final bounded = requested.clamp(-6.0, 6.0);
  final headroom = math.max(0.0, -3.0 - measured.samplePeakDbfs);
  return SmartGainAdvice(
    targetLufs: targetLufs,
    measuredLufs: loudness,
    requestedDb: requested,
    recommendedDb: math.min(bounded, headroom),
    peakLimited: bounded > headroom,
  );
}

/// 小步閉環校正：每一步重新量實際音訊，不假設 0–100 音量等於線性振幅或 dB。
int nextMeasuredVolume({
  required int currentVolume,
  required double currentLufs,
  required double targetLufs,
  required double samplePeakDbfs,
  double? measuredDbPerUnit,
}) {
  if (!currentLufs.isFinite ||
      !targetLufs.isFinite ||
      !samplePeakDbfs.isFinite) {
    throw StateError('A valid audio measurement is required');
  }
  final error = targetLufs - currentLufs;
  if (error.abs() <= 0.7) return currentVolume;
  if (error > 0 && samplePeakDbfs >= -3) return currentVolume;
  var step =
      measuredDbPerUnit != null &&
          measuredDbPerUnit.isFinite &&
          measuredDbPerUnit > 0.03
      ? (error / measuredDbPerUnit).round().clamp(-3, 3)
      : error > 0
      ? 1
      : -1;
  if (step == 0) step = error > 0 ? 1 : -1;
  return (currentVolume + step).clamp(0, 100);
}

/// Measures how many dB one unit of Preset Volume changed near these takes.
double measuredVolumeSlope({
  required LoudnessMeasurement baseline,
  required int baselineVolume,
  required LoudnessMeasurement calibration,
  required int calibrationVolume,
}) {
  final span = calibrationVolume - baselineVolume;
  final delta =
      (calibration.lufs ?? double.nan) - (baseline.lufs ?? double.nan);
  final slope = delta / span;
  if (span.abs() < 4 ||
      delta.abs() < 0.8 ||
      !slope.isFinite ||
      slope <= 0 ||
      !baseline.rmsDbfs.isFinite ||
      !calibration.rmsDbfs.isFinite ||
      ((calibration.rmsDbfs - baseline.rmsDbfs) - delta).abs() > 2) {
    throw StateError(
      'The takes do not show a consistent volume change. Replay the same phrase at levels at least 4 points apart.',
    );
  }
  return slope;
}

/// Keep estimates near the calibrated region and round towards the current
/// value so a discrete step does not exceed the requested dB/headroom.
int matchedPresetVolume({
  required int volume,
  required LoudnessMeasurement audio,
  required double targetLufs,
  required double slope,
  required int measuredSpan,
}) {
  if (!slope.isFinite || slope <= 0 || measuredSpan <= 0) {
    throw StateError('A valid Preset Volume calibration is required');
  }
  final advice = adviseGain(targetLufs: targetLufs, measured: audio);
  if (advice.recommendedDb.abs() <= 0.7) return volume;
  final step = (advice.recommendedDb / slope).clamp(
    -measuredSpan,
    measuredSpan,
  );
  return (volume + step.truncate()).clamp(0, 100);
}
