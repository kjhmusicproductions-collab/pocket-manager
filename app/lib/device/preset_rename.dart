import '../model/preset_archive.dart';
import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../protocol/preset_name_codec.dart';
import 'preset_session.dart';
import 'preset_transaction.dart';

/// A rename saves the selected sound under a new name. It must never replay
/// model/parameter commands: selecting a model can reset its parameters.
Future<String> renameStoredPreset(
  PresetSession session,
  int slot,
  String name, {
  required Future<String> Function(PresetArchive) persistBackup,
}) async {
  session.requireSupportedModel();
  final codec = PresetNameCodec(session.data.characters);
  if (slot < 1 ||
      slot > 50 ||
      name.isEmpty ||
      name.length > 10 ||
      normalizedPresetName(codec, name) != name) {
    throw const FormatException(
      'Use a User slot and 1–10 supported characters',
    );
  }
  final preset = PresetRef(.user, slot);
  final names = await session.readNames();
  await session.select(preset);
  final before = await session.capture(names[preset]!);
  final renamed = PresetSnapshot({...before.document, 'presetName': name});
  return PresetTransaction(
    _RenameAccess(session, slot, before),
  ).write({slot: renamed}, persistBackup: persistBackup);
}

class _RenameAccess implements PresetSlotAccess {
  _RenameAccess(this.session, this.slot, this.before);
  final PresetSession session;
  final int slot;
  final PresetSnapshot before;
  @override
  String get model => session.model.name;
  @override
  Future<PresetSnapshot> readSlot(int slot) async {
    session.checkConnection();
    if (slot != this.slot) throw StateError('Rename slot changed');
    return before;
  }

  @override
  void validate(PresetSnapshot snapshot) {
    assertSamePreset(before.document, snapshot.document);
  }

  @override
  Future<void> writeSlot(int slot, PresetSnapshot snapshot) async {
    // A physical edit during local backup must not be saved accidentally.
    final live = await session.capture(before.name);
    assertSamePreset(before.document, live.document);
    await session.saveVerified(slot, snapshot.name, snapshot);
  }
}
