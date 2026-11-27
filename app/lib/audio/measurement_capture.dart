import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import '../model/smart_gain.dart';

/// 只在使用者按錄音後要求權限；音訊留在記憶體，量測完即釋放。
class MeasurementCapture {
  final AudioRecorder recorder = AudioRecorder();
  bool cancelled = false;
  bool _disposed = false;

  Future<List<InputDevice>> devices() async {
    if (!await recorder.hasPermission()) {
      throw StateError('Audio input permission is required');
    }
    return recorder.listInputDevices();
  }

  Future<LoudnessMeasurement> capture(
    InputDevice device, {
    required int seconds,
    required void Function(int remaining) onTick,
  }) async {
    if (cancelled || _disposed) throw StateError('Measurement cancelled');
    if (!await recorder.hasPermission()) {
      throw StateError('Audio input permission is required');
    }
    final buffer = BytesBuilder(copy: false);
    Object? streamError;
    final stream = await recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 48000,
        numChannels: 2,
        device: device,
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
      ),
    );
    final subscription = stream.listen(
      buffer.add,
      onError: (Object error) {
        streamError = error;
      },
    );
    try {
      for (var tick = seconds; tick > 0; tick--) {
        onTick(tick);
        await Future<void>.delayed(const Duration(seconds: 1));
        if (cancelled) throw StateError('Measurement cancelled');
        if (streamError != null) {
          throw StateError('Audio input failed: $streamError');
        }
      }
      await recorder.stop();
      await subscription.cancel();
      final result = measurePcm16(buffer.takeBytes());
      if (result.seconds < seconds * 0.8) {
        throw StateError('Incomplete audio capture. Check the input device.');
      }
      return result;
    } finally {
      await recorder.stop();
      await subscription.cancel();
    }
  }

  void cancel() {
    cancelled = true;
  }

  void reset() {
    cancelled = false;
  }

  Future<void> dispose() async {
    _disposed = true;
    cancelled = true;
    await recorder.dispose();
  }
}
