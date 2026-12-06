import 'dart:typed_data';

import 'clo_codec.dart';
import 'crc16_modbus.dart';
import 'ir_upload_frame.dart';
import 'sysex_chunk_upload.dart';

enum CfwAssetBank {
  ir(0x28, 0x21, 0x22, 4, 0x0a100000, 10, 2048),
  clone(0x29, 0x25, 0x26, 3, 0x0f000000, 15, 2696);

  const CfwAssetBank(
    this.longCommand,
    this.uploadCommand,
    this.renameCommand,
    this.commitDomain,
    this.baseAddress,
    this.shortNameLimit,
    this.payloadLength,
  );

  final int longCommand;
  final int uploadCommand;
  final int renameCommand;
  final int commitDomain;
  final int baseAddress;
  final int shortNameLimit;
  final int payloadLength;

  int get shortNameCommand => uploadCommand - 1;
}

typedef CfwAssetSlot = ({int slot, bool occupied, String name});

/// Pocket Master CFW 1.1.5 media protocol, separate from the stock five-slot
/// format. The wire layouts were checked against the public CFW web editor.
class CfwAssetFrames {
  static const slotCount = 10;
  static const nameLimit = 30;
  static final _validName = RegExp(r'^[\x20-\x7e]+$');

  static bool validName(String name) =>
      name.trim().isNotEmpty &&
      name.length <= nameLimit &&
      _validName.hasMatch(name) &&
      !name.contains('"') &&
      !name.contains('`');

  static String namesRequest(CfwAssetBank bank) =>
      SysexChunkUpload.frame(1, 0, [0x12, bank.longCommand]);

  /// Unpacks a DataFrame, including the synthetic header of a reassembled
  /// multi-packet response. That header has a zero length field.
  static Uint8List? payload(String hex) {
    if (!hex.startsWith('8080F0') ||
        !hex.endsWith('F7') ||
        hex.length < 24 ||
        (hex.length - 24) % 4 != 0) {
      return null;
    }
    final body = hex.substring(6, hex.length - 2);
    if (!RegExp(r'^(0[0-9A-F])+$').hasMatch(body)) return null;
    final bytes = Uint8List.fromList([
      for (var i = 0; i < body.length; i += 4)
        int.parse(body[i + 1] + body[i + 3], radix: 16),
    ]);
    if (bytes[3] != 0 && bytes[3] != bytes.length - 4) return null;
    return Uint8List.sublistView(bytes, 4);
  }

  /// No stock fallback. A partial response cannot authorize a slot write.
  static List<CfwAssetSlot>? readNames(CfwAssetBank bank, String hex) {
    final data = payload(hex);
    if (data == null ||
        data.length != 4 + slotCount * 32 ||
        data[0] != 0x12 ||
        data[1] != bank.longCommand ||
        data[2] != 1 ||
        data[3] != slotCount) {
      return null;
    }
    return List.unmodifiable([
      for (var i = 0; i < slotCount; i++)
        (
          slot: i + 1,
          occupied: data[4 + i * 32] != 0,
          name: String.fromCharCodes(
            data.skip(5 + i * 32).take(31).takeWhile((b) => b != 0),
          ),
        ),
    ]);
  }

  static List<String> upload(
    CfwAssetBank bank,
    int slot,
    String name,
    Uint8List audio,
  ) {
    _checkName(name);
    if (name.length > bank.shortNameLimit ||
        audio.length != bank.payloadLength) {
      throw const FormatException('Invalid CFW upload name or audio length');
    }
    final blob = Uint8List(74 + audio.length)
      ..[0] = 0x11
      ..[1] = bank.uploadCommand
      ..setRange(10, 10 + name.length, name.codeUnits)
      ..setRange(74, 74 + audio.length, audio);
    _writeAddress(blob, 6, bank, slot);
    return SysexChunkUpload.buildChunks(blob);
  }

  static List<String> rename(CfwAssetBank bank, int slot, String name) {
    _checkName(name);
    final long = name.length > bank.shortNameLimit;
    final blob = Uint8List(long ? 38 : 22)
      ..[0] = 0x11
      ..[1] = long ? bank.longCommand : bank.renameCommand
      ..setRange(6, 6 + name.length, name.codeUnits);
    _writeAddress(blob, 2, bank, slot);
    return SysexChunkUpload.buildChunks(blob);
  }

  static Uint8List irPayload(List<int> samples) => Uint8List.sublistView(
    IrUploadFrame.buildBlob(slot: 0, name: '', samples: samples),
    74,
  );

  /// CFW accepts both the full and pedal-sized CLO. Preserve the original
  /// header and sample bytes when preparing the shorter on-wire variant.
  static Uint8List clonePayload(Uint8List bytes, {double trimDb = 0}) {
    final length = bytes.length;
    if (length != CloCodec.totalSize &&
        length != CfwAssetBank.clone.payloadLength) {
      throw const FormatException('Expected a full or pedal-sized CLO file');
    }
    final data = ByteData.sublistView(bytes);
    if (data.getUint32(0, Endian.little) != CloCodec.magic ||
        data.getUint32(4, Endian.little) != length ||
        data.getUint32(20, Endian.little) != length - 136 ||
        data.getUint32(124, Endian.little) != CloCodec.arrayALength ||
        data.getUint32(132, Endian.little) != (length - 648) ~/ 4 ||
        data.getUint16(8, Endian.big) !=
            Crc16Modbus.ofBytes(bytes.sublist(12))) {
      throw const FormatException('Invalid CLO header or checksum');
    }
    if (length == CfwAssetBank.clone.payloadLength && trimDb == 0) return bytes;
    final trimmed = bytes.sublist(0, CfwAssetBank.clone.payloadLength);
    final upload = ByteData.sublistView(trimmed);
    if (trimDb != 0) CloCodec.trimOutput(upload, trimDb);
    upload
      ..setUint32(4, trimmed.length, Endian.little)
      ..setUint32(20, trimmed.length - 136, Endian.little)
      ..setUint32(132, CloCodec.uploadArrayBTaps, Endian.little)
      ..setUint16(8, Crc16Modbus.ofBytes(trimmed.sublist(12)), Endian.big);
    return trimmed;
  }

  static void _checkName(String name) {
    if (!validName(name)) {
      throw const FormatException(
        'Use 1–30 printable ASCII characters, without double quotes or backticks',
      );
    }
  }

  static void _writeAddress(
    Uint8List blob,
    int offset,
    CfwAssetBank bank,
    int slot,
  ) {
    RangeError.checkValueInInterval(slot, 1, slotCount, 'slot');
    ByteData.sublistView(
      blob,
    ).setUint32(offset, bank.baseAddress + slot - 1, Endian.little);
  }
}
