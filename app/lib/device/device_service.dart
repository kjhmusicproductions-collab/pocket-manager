import 'dart:async';
import 'dart:typed_data';

import '../protocol/cfw_asset_frames.dart';
import '../protocol/cfw_preset_data.dart';
import '../protocol/inbound_message.dart';
import '../protocol/sysex_chunk_upload.dart';
import 'ack_waiter.dart';
import 'cfw_version_marker.dart';
import 'inbound_pipeline.dart';
import 'transport.dart';

/// Outcome of a User-IR write (upload / rename / clear).
enum IrWriteResult {
  /// Every chunk was ACKed and the pedal sent its flash-commit notification —
  /// the change persisted.
  committed,

  /// A chunk was never ACKed (transport/timeout) — the write did not go through.
  noAck,

  /// Every chunk was ACKed but the pedal never sent its commit notification.
  /// The pedal is latched in its non-committing state — a `clear` op leaves it
  /// there (verified on the wire: it blocks the official tool too) until the
  /// pedal is power-cycled — so the write was accepted but did NOT stick.
  notCommitted,
}

/// Bridges a [Transport] (USB or BLE) to the classified protocol stream.
///
/// Transport-agnostic: everything above it works in terms of [InboundMessage]s
/// and command-hex strings; the package-specific framing lives in the
/// [Transport] impls. The package transports init lazily on connect, so
/// [startListening] is synchronous.
class DeviceService {
  DeviceService(this._transport);

  final Transport _transport;
  int _connectionEpoch = 0;
  int get connectionEpoch => _connectionEpoch;
  void invalidateConnection() {
    _connectionEpoch++;
  }

  Stream<InboundMessage>? _inbound;
  StreamSubscription<InboundMessage>? _keepAlive;

  /// Registers the session keep-alive so the native event sink is active before
  /// any connect(), guaranteeing no device message is dropped in the startup
  /// window. Safe to call more than once.
  void startListening() {
    _keepAlive ??= inbound.listen((_) {}, onError: (_) {});
  }

  /// Kept for standalone (test) use: loads the native libs then listens.
  Future<void> init() async {
    await initTransports();
    startListening();
  }

  /// Releases the keep-alive subscription and disconnects the transport. Runs on
  /// provider dispose (a transport switch rebuilds the service), so the outgoing
  /// transport's device connection is closed rather than left open.
  Future<void> dispose() async {
    invalidateConnection();
    await _keepAlive?.cancel();
    await _transport.disconnect();
  }

  /// Classified inbound messages for the whole session (broadcast so multiple
  /// providers/widgets can listen). The transport supplies F0-led raw packets
  /// (and taps them for [TrafficLog]).
  Stream<InboundMessage> get inbound =>
      _inbound ??= classifyInbound(_transport.rawPackets()).asBroadcastStream();

  /// Connection-state events (true/false), or null for a transport (USB) that
  /// has none.
  Stream<bool>? get connectionEvents => _transport.connectionEvents();

  /// Connects to the pedal ([target] overrides the transport's default device).
  Future<void> connect({String? target}) async {
    invalidateConnection();
    await _transport.connect(target: target);
  }

  /// Sends a stored command frame hex (the transport applies its own framing).
  Future<void> _writes = Future<void>.value();

  Future<void> sendFrame(String frameHex) {
    final epoch = _connectionEpoch;
    final write = _writes.then((_) {
      if (epoch != _connectionEpoch) {
        throw StateError('Connection changed; queued write cancelled');
      }
      return _transport.sendFrame(frameHex);
    });
    _writes = write.then((_) {}, onError: (_) {});
    return write;
  }

  /// Standard MIDI CC over the same ordered USB/BLE output queue as SysEx.
  Future<void> sendControlChange(int channel, int control, int value) {
    RangeError.checkValueInInterval(channel, 1, 16, 'channel');
    RangeError.checkValueInInterval(control, 0, 127, 'control');
    RangeError.checkValueInInterval(value, 0, 127, 'value');
    final body = [0xB0 | (channel - 1), control, value]
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    return sendFrame('8080$body');
  }

  /// Wait until edits already queued by sliders have reached the transport.
  Future<void> flushWrites() => _writes;

  /// Sends [frameHex] and resolves true if the device ACKs before [timeout].
  Future<bool> sendAndAwaitAck(
    String frameHex, {
    Duration timeout = const Duration(milliseconds: 800),
  }) => awaitAck(inbound, () => sendFrame(frameHex), timeout: timeout);

  /// Serializes `DataFrame`-reading round-trips. The inbound stream carries no
  /// correlation id, so two overlapping `awaitFirst(DataFrame)` requests (e.g. a
  /// preset-state dump and a global-settings dump) would each complete on
  /// *whichever* dump arrives first — a state request could decode a global
  /// reply, or vice versa. Chaining them guarantees only one is subscribed at a
  /// time.
  Future<void> _ioGate = Future<void>.value();
  Future<T> _serialized<T>(Future<T> Function() body) {
    final result = _ioGate.then((_) => body());

    _ioGate = result.then((_) {}, onError: (_) {});

    return result;
  }

  /// Distinctive substring of the device's unsolicited IR-commit notification
  /// (`…0102010B0004…`; domain `04` = IR), sent after an IR upload / rename /
  /// clear once the flash write finishes. The `0004` domain distinguishes it
  /// from a preset commit (`…0001`).
  static const _irCommitSig = '0102010B0004';

  /// Clone/User-Profile commit notification (`…0102010B0003…`; domain `03` =
  /// User Profile, vs `04` = IR), sent after a clone-profile upload commits.
  static const _cloneCommitSig = '0102010B0003';

  /// Uploads a User-IR: sends each chunk, awaits the ACK, then the IR commit.
  Future<IrWriteResult> uploadIr(
    List<String> chunkFrames, {
    void Function(int sent, int total)? onProgress,
    Duration ackTimeout = const Duration(milliseconds: 1200),
    int ackRetries = 10,
    Duration commitTimeout = const Duration(seconds: 5),
  }) => _writeChunks(
    chunkFrames,
    _irCommitSig,
    onProgress: onProgress,
    ackTimeout: ackTimeout,
    ackRetries: ackRetries,
    commitTimeout: commitTimeout,
  );

  /// Uploads a clone profile (`.clo`) into a User-Profile slot: same chunked
  /// transport as [uploadIr], but awaits the clone commit ([_cloneCommitSig]).
  Future<IrWriteResult> uploadClone(
    List<String> chunkFrames, {
    void Function(int sent, int total)? onProgress,
    Duration ackTimeout = const Duration(milliseconds: 1200),
    int ackRetries = 10,
    Duration commitTimeout = const Duration(seconds: 5),
  }) => _writeChunks(
    chunkFrames,
    _cloneCommitSig,
    onProgress: onProgress,
    ackTimeout: ackTimeout,
    ackRetries: ackRetries,
    commitTimeout: commitTimeout,
  );

  /// Sends each chunk frame and waits for the device's ACK before the next
  /// (retransmitting a dropped ACK), reporting progress via [onProgress], then
  /// waits for the device's commit notification matching [commitSig]. Returns an
  /// [IrWriteResult] (committed / no-ACK / accepted-but-not-committed).
  /// Serialized against other round-trips — the pedal handles one at a time.
  Future<IrWriteResult> _writeChunks(
    List<String> chunkFrames,
    String commitSig, {
    void Function(int sent, int total)? onProgress,
    Duration ackTimeout = const Duration(milliseconds: 1200),
    int ackRetries = 10,
    Duration commitTimeout = const Duration(seconds: 5),
  }) => _serialized(() async {
    final total = chunkFrames.length;

    for (final (i, frame) in chunkFrames.indexed) {
      // The pedal intermittently drops a single chunk's ACK. The official tool
      // tolerates a multi-second stall and RETRANSMITS the same seq (the device
      // accepts the duplicate) instead of aborting; a partial blob is never
      // committed. Mirror that: re-send on timeout up to [ackRetries] times so
      // one dropped ACK can't silently truncate the upload.
      var acked = false;

      for (var attempt = 0; attempt < ackRetries && !acked; attempt++) {
        acked = await sendAndAwaitAck(frame, timeout: ackTimeout);
      }

      if (!acked) return .noAck;

      onProgress?.call(i + 1, total);
    }

    // The pedal commits asynchronously (a flash write, ~2-3s) and signals
    // completion with an unsolicited notification. Wait for it: its arrival is
    // the only proof the change actually persisted. If it never comes, every
    // chunk was ACKed but the pedal is latched in its non-committing state (a
    // `clear` leaves it there until a power-cycle) — the write did not stick, so
    // the caller can tell the user rather than falsely report success.
    final committed = await awaitFirst<bool>(
      inbound,
      () async {},
      (m) => m is DataFrame && m.hex.toUpperCase().contains(commitSig)
          ? true
          : null,
      timeout: commitTimeout,
    );

    return (committed ?? false) ? .committed : .notCommitted;
  });

  /// Session-init request (`020300`) the official tool sends first on connect.
  /// It is a precondition for the pedal to commit User-IR writes to flash:
  /// without it, upload/rename/clear are ACKed but never committed (no
  /// `0102010B0004`), so changes don't persist. Best-effort; returns the
  /// reassembled response (device replies `1130…`), or null on timeout.
  static const _sessionInitRequest = '8080F0050900010000000201020300F7';
  Future<String?> enterEditSession({
    Duration timeout = const Duration(seconds: 1),
  }) => _serialized(
    () => awaitFirst<String>(
      inbound,
      () => sendFrame(_sessionInitRequest),
      (m) => m is DataFrame ? m.hex : null,
      timeout: timeout,
    ),
  );

  /// Request current preset state (`020401`) and returns the reassembled dump
  /// frame hex, or null on timeout.
  static const _stateRequest = '8080F0000900010000000201020401F7';
  Future<String?> requestStateDump({
    Duration timeout = const Duration(seconds: 1),
  }) => _serialized(
    () => awaitFirst<String>(
      inbound,
      () => sendFrame(_stateRequest),
      (m) =>
          m is DataFrame &&
              m.hex.length >= 30 &&
              m.hex.substring(22, 30).toUpperCase() == '01020401'
          ? m.hex
          : null,
      timeout: timeout,
    ),
  );

  /// Read current physical slot (12 43). Used only by enabled, connected
  /// setlist routing; some firmware/transport paths do not push every change.
  static const _presetIndexRequest = '8080F0000700010000000201020403F7';
  Future<String?> requestPresetIndex({
    Duration timeout = const Duration(seconds: 1),
  }) => _serialized(
    () => awaitFirst<String>(
      inbound,
      () => sendFrame(_presetIndexRequest),
      (m) =>
          m is DataFrame &&
              m.hex.length >= 38 &&
              m.hex.substring(22, 30).toUpperCase() == '01020403'
          ? m.hex
          : null,
      timeout: timeout,
    ),
  );

  /// Request the device-global settings dump (`020102 0100`); returns the
  /// reassembled frame hex, or null on timeout.
  static const _globalRequest = '8080F00B0900010000000201020100F7';
  Future<String?> requestGlobalSettings({
    Duration timeout = const Duration(seconds: 1),
  }) => _serialized(
    () => awaitFirst<String>(
      inbound,
      () => sendFrame(_globalRequest),
      (m) =>
          m is DataFrame &&
              m.hex.length >= 30 &&
              m.hex.substring(22, 30).toUpperCase() == '01020100'
          ? m.hex
          : null,
      timeout: timeout,
    ),
  );

  /// Request all 100 preset names (`020400`); returns the reassembled dump
  /// frame hex, or null on timeout. One reassembled DataFrame (verified live).
  static const _presetNamesRequest = '8080F0000E00010000000201020400F7';
  Future<String?> requestPresetNames({
    Duration timeout = const Duration(seconds: 2),
  }) => _serialized(
    () => awaitFirst<String>(
      inbound,
      () => sendFrame(_presetNamesRequest),
      (m) =>
          m is DataFrame &&
              m.hex.length >= 30 &&
              m.hex.substring(22, 30).toUpperCase() == '01020400'
          ? m.hex
          : null,
      timeout: timeout,
    ),
  );

  /// Request a 5-slot user-name dump — [requestHex] is [cloneNamesRequest]
  /// (User Profiles) or [irNamesRequest] (User IRs). Returns the reassembled
  /// frame hex, or null on timeout. Serialized against other DataFrame reads.
  static const cloneNamesRequest = '8080F0030500010000000201020204F7';
  static const irNamesRequest = '8080F0020900010000000201020200F7';
  Future<String?> requestUserNames(
    String requestHex, {
    Duration timeout = const Duration(seconds: 1),
  }) => _serialized(
    () => awaitFirst<String>(
      inbound,
      () => sendFrame(requestHex),
      (m) => m is DataFrame ? m.hex : null,
      timeout: timeout,
    ),
  );

  Future<bool> sendCfwPresetCommand(String frame) async =>
      (await awaitFirst<int>(
        inbound,
        () => sendFrame(frame),
        _cfwAckStatus,
        timeout: const Duration(seconds: 2),
      )) ==
      0;

  static int? _cfwAckStatus(InboundMessage message) {
    if (message is AckMessage) return 0;
    if (message is! DataFrame) return null;
    final data = CfwAssetFrames.payload(message.hex);
    return data != null &&
            data.length >= 2 &&
            data[0] == 0x14 &&
            data[1] == 0x08
        ? (data.length > 2 ? data[2] : 0)
        : null;
  }

  Future<Uint8List?> requestCfwPresetData(
    CfwPresetRead kind,
    int slot, {
    Duration timeout = const Duration(seconds: 3),
  }) {
    final epoch = connectionEpoch;
    return _serialized(() async {
      if (epoch != connectionEpoch) return null;
      final bytes = await awaitFirst<Uint8List>(
        inbound,
        () => sendFrame(kind.request(slot)),
        (message) =>
            message is DataFrame ? kind.reply(message.hex, slot) : null,
        timeout: timeout,
      );
      return epoch == connectionEpoch ? bytes : null;
    });
  }

  Future<String?> requestCfwVersion({
    Duration timeout = const Duration(milliseconds: 1200),
  }) {
    final epoch = connectionEpoch;
    return _serialized(() async {
      if (epoch != connectionEpoch) return null;
      final version = await awaitFirst<String>(
        inbound,
        () => sendFrame(SysexChunkUpload.frame(1, 0, const [0x12, 0x2a])),
        (message) => message is DataFrame
            ? cfwVersionFromCapabilities(message.hex)
            : null,
        timeout: timeout,
      );
      return epoch == connectionEpoch ? version : null;
    });
  }

  Future<List<CfwAssetSlot>> readCfwAssetSlots(
    CfwAssetBank bank, {
    Duration timeout = const Duration(seconds: 2),
  }) {
    final epoch = connectionEpoch;
    return _serialized(() => _readCfwAssetSlots(bank, epoch, timeout));
  }

  /// Holds the I/O gate across preflight, writes and readback. When [audio]
  /// is absent, only the slot name is written.
  Future<List<CfwAssetSlot>> writeCfwAsset({
    required CfwAssetBank bank,
    required CfwAssetSlot expected,
    required String name,
    Uint8List? audio,
    void Function(String)? onProgress,
    Duration readTimeout = const Duration(seconds: 2),
    Duration ackTimeout = const Duration(milliseconds: 1200),
    Duration uploadCommitTimeout = const Duration(seconds: 8),
    Duration renameCommitTimeout = const Duration(seconds: 3),
  }) {
    final epoch = connectionEpoch;
    return _serialized(() async {
      final before = await _readCfwAssetSlots(bank, epoch, readTimeout);
      final slot = expected.slot;
      RangeError.checkValueInInterval(slot, 1, before.length, 'slot');
      final current = before[slot - 1];
      if (current != expected) {
        throw StateError('Slot $slot changed. Refresh slots and try again.');
      }

      final renameFrames = CfwAssetFrames.rename(bank, slot, name);
      if (audio == null) {
        if (!current.occupied) throw StateError('Slot $slot is empty.');
        if (current.name == name) return before;
      } else {
        // A different name proves that the audio upload reached this slot,
        // even when replacing an asset under the same final name.
        final needsStaging =
            name.length > bank.shortNameLimit || current.name == name;
        final stagingName = needsStaging
            ? (current.name == 'PM Upload' ? 'PM Stage' : 'PM Upload')
            : name;
        final frames = CfwAssetFrames.upload(bank, slot, stagingName, audio);
        await _selectCfwAssetBank(bank, epoch, readTimeout);
        onProgress?.call('Uploading to slot $slot…');
        final allAcked = await _sendCfwAssetChunks(
          bank,
          frames,
          epoch,
          ackTimeout,
          uploadCommitTimeout,
          onProgress: (sent, total) =>
              onProgress?.call('Uploading to slot $slot · $sent/$total'),
        );
        if (!allAcked) {
          throw StateError(
            'Upload acknowledgement missing for slot $slot. Refresh slots before retrying.',
          );
        }
        onProgress?.call('Reading back slot $slot…');
        final uploaded = await _verifyCfwAssetName(
          bank,
          slot,
          stagingName,
          epoch,
          readTimeout,
        );
        if (stagingName == name) return uploaded;
      }

      if (audio != null) {
        // The CFW editor allows extra time after upload on BLE.
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
      onProgress?.call('Renaming slot $slot…');
      try {
        if (name.length <= bank.shortNameLimit) {
          await _selectCfwAssetBank(bank, epoch, readTimeout);
        }
        // Some CFW renames persist even when the final ACK is absent.
        await _sendCfwAssetChunks(
          bank,
          renameFrames,
          epoch,
          ackTimeout,
          renameCommitTimeout,
        );
        return await _verifyCfwAssetName(bank, slot, name, epoch, readTimeout);
      } catch (error) {
        if (audio == null) rethrow;
        throw StateError(
          'Audio reached slot $slot; rename could not be verified. Refresh slots before renaming again. $error',
        );
      }
    });
  }

  void _checkAssetConnection(int epoch) {
    if (connectionEpoch != epoch) {
      throw StateError('Connection changed. Refresh hardware slots.');
    }
  }

  Future<List<CfwAssetSlot>> _readCfwAssetSlots(
    CfwAssetBank bank,
    int epoch,
    Duration timeout,
  ) async {
    _checkAssetConnection(epoch);
    final slots = await awaitFirst<List<CfwAssetSlot>>(
      inbound,
      () => sendFrame(CfwAssetFrames.namesRequest(bank)),
      (message) => message is DataFrame
          ? CfwAssetFrames.readNames(bank, message.hex)
          : null,
      timeout: timeout,
    );
    _checkAssetConnection(epoch);
    if (slots == null) {
      throw StateError('The pedal did not return a complete CFW slot list.');
    }
    return slots;
  }

  /// The editor enters the legacy bank context for its short-format writes.
  /// The short reply is only a context signal, never used as a slot snapshot.
  Future<void> _selectCfwAssetBank(
    CfwAssetBank bank,
    int epoch,
    Duration timeout,
  ) async {
    _checkAssetConnection(epoch);
    await awaitFirst<bool>(
      inbound,
      () => sendFrame(
        SysexChunkUpload.frame(1, 0, [0x12, bank.shortNameCommand]),
      ),
      (message) {
        if (message is! DataFrame) return null;
        final data = CfwAssetFrames.payload(message.hex);
        return data != null &&
                data.length >= 2 &&
                data[0] == 0x12 &&
                data[1] == bank.shortNameCommand
            ? true
            : null;
      },
      timeout: timeout,
    );
    _checkAssetConnection(epoch);
  }

  Future<List<CfwAssetSlot>> _verifyCfwAssetName(
    CfwAssetBank bank,
    int slot,
    String name,
    int epoch,
    Duration timeout,
  ) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final slots = await _readCfwAssetSlots(bank, epoch, timeout);
      final actual = slots[slot - 1];
      if (actual.occupied && actual.name == name) return slots;
      if (attempt < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    throw StateError(
      'Slot $slot did not read back as "$name". Refresh slots before retrying.',
    );
  }

  Future<bool> _sendCfwAssetChunks(
    CfwAssetBank bank,
    List<String> frames,
    int epoch,
    Duration ackTimeout,
    Duration commitTimeout, {
    void Function(int sent, int total)? onProgress,
  }) async {
    await flushWrites().timeout(ackTimeout);
    _checkAssetConnection(epoch);
    final commit = Completer<void>();
    final listener = inbound.listen((message) {
      if (message is! DataFrame || commit.isCompleted) return;
      final data = CfwAssetFrames.payload(message.hex);
      if (data != null &&
          data.length >= 3 &&
          data[0] == 0x12 &&
          data[1] == 0x1b &&
          data[2] == bank.commitDomain) {
        commit.complete();
      }
    });
    try {
      for (final (i, frame) in frames.indexed) {
        _checkAssetConnection(epoch);
        final status = await awaitFirst<int>(
          inbound,
          () => sendFrame(frame),
          _cfwAckStatus,
          timeout: ackTimeout,
        );
        _checkAssetConnection(epoch);
        if (status == null) return false;
        if (status != 0) {
          throw StateError('The pedal refused the write (status $status).');
        }
        onProgress?.call(i + 1, frames.length);
      }
      // The notification is an optimization signal. Slot readback decides
      // whether the operation succeeded, even when this packet is dropped.
      await commit.future.timeout(commitTimeout, onTimeout: () {});
      _checkAssetConnection(epoch);
      return true;
    } finally {
      await listener.cancel();
    }
  }

  Future<void> disconnect() async {
    invalidateConnection();
    await _transport.disconnect();
  }
}
