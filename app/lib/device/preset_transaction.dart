import '../model/preset_archive.dart';
import 'preset_session.dart';

abstract interface class PresetSlotAccess {
  String get model;
  Future<PresetSnapshot> readSlot(int slot);
  void validate(PresetSnapshot snapshot);
  Future<void> writeSlot(int slot, PresetSnapshot snapshot);
}

class PresetWriteFailure implements Exception {
  PresetWriteFailure(
    this.cause,
    this.backupId,
    this.verified,
    this.uncertainSlot,
  );
  final Object cause;
  final String backupId;
  final List<int> verified;
  final int? uncertainSlot;
  @override
  String toString() =>
      'Hardware write incomplete. Verified slots: ${verified.join(', ')}; unverified slot: $uncertainSlot. Recovery backup: $backupId. $cause';
}

/// 所有 flash 操作共用流程：先驗證整批、備份每個目的槽，再寫入與讀回。
/// 韌體沒有原子 commit，失敗時保留原始備份與已確認進度，不盲目重送。
class PresetTransaction {
  PresetTransaction(this.access);
  final PresetSlotAccess access;
  Future<String> write(
    Map<int, PresetSnapshot> targets, {
    required Future<String> Function(PresetArchive) persistBackup,
    void Function(int completed, int total)? progress,
  }) async {
    if (targets.isEmpty || targets.keys.any((slot) => slot < 1 || slot > 50)) {
      throw const FormatException('Invalid User write targets');
    }
    for (final snapshot in targets.values) {
      access.validate(snapshot);
    }
    final before = <int, Map<String, dynamic>>{};
    for (final slot in targets.keys) {
      before[slot] = (await access.readSlot(slot)).document;
    }
    final backup = PresetArchive(deviceModel: access.model, slots: before);
    final id = await persistBackup(backup);
    if (id.isEmpty) throw StateError('Backup persistence was not confirmed');
    final verified = <int>[];
    for (final entry in targets.entries) {
      try {
        await access.writeSlot(entry.key, entry.value);
        verified.add(entry.key);
        progress?.call(verified.length, targets.length);
      } catch (e) {
        throw PresetWriteFailure(e, id, List.unmodifiable(verified), entry.key);
      }
    }
    return id;
  }
}
