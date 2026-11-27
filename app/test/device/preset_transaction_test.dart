import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/preset_session.dart';
import 'package:sonicmaster/device/preset_transaction.dart';
import 'package:sonicmaster/model/preset_archive.dart';
import 'package:sonicmaster/model/slot_move.dart';

class _Slots implements PresetSlotAccess {
  @override String get model=>'pocketMaster';
  final contents={for(var slot=1;slot<=50;slot++)slot:PresetSnapshot({'presetName':'Tone$slot','value':slot})};
  final writes=<int>[];
  int? failSlot;
  bool backupSaved=false;
  @override Future<PresetSnapshot> readSlot(int slot)async=>contents[slot]!;
  @override void validate(PresetSnapshot snapshot){if(snapshot.name.isEmpty)throw const FormatException('Missing name');}
  @override Future<void> writeSlot(int slot,PresetSnapshot snapshot)async{
    expect(backupSaved,isTrue,reason:'第一個硬體寫入前必須完成備份');
    writes.add(slot);
    if(slot==failSlot){contents[slot]=PresetSnapshot({'presetName':'uncertain'});throw StateError('Disconnected');}
    contents[slot]=PresetSnapshot(snapshot.document);
  }
}
void main(){
  test('拖曳插入依序移動真正槽位，並在寫入前保存完整原始範圍',()async{
    final device=_Slots();final mapping=planSlotMove(5,1);
    final targets={for(final e in mapping.entries)e.key:device.contents[e.value]!};
    PresetArchive? backup;
    await PresetTransaction(device).write(targets,persistBackup:(value)async{
      expect(device.writes,isEmpty);backup=value;device.backupSaved=true;return 'backup-1';
    });
    expect([for(var n=1;n<=6;n++)device.contents[n]!.document['value']],[1,5,2,3,4,6]);
    expect(backup!.slots.keys.toSet(),{2,3,4,5});
    expect(backup!.slots[2]!['value'],2);
  });
  test('備份失敗與無效預設都在零寫入時停止',()async{
    final device=_Slots();
    await expectLater(PresetTransaction(device).write({1:device.contents[2]!},persistBackup:(_)async=>throw StateError('Quota exceeded')),throwsStateError);
    expect(device.writes,isEmpty);
    await expectLater(PresetTransaction(device).write({1:device.contents[2]!,2:PresetSnapshot({'presetName':''})},persistBackup:(_)async=>'not reached'),throwsFormatException);
    expect(device.writes,isEmpty);
  });
  test('中途失敗停止後續覆寫，記錄已確認槽位與不確定槽位',()async{
    final device=_Slots()..failSlot=2;
    PresetWriteFailure? failure;
    try{
      await PresetTransaction(device).write({1:device.contents[3]!,2:device.contents[4]!,3:device.contents[5]!},persistBackup:(_)async{device.backupSaved=true;return 'restore-me';});
    }on PresetWriteFailure catch(e){failure=e;}
    expect(device.writes,[1,2]);
    expect(failure!.verified,[1]);expect(failure.uncertainSlot,2);expect(failure.backupId,'restore-me');
    expect(device.contents[3]!.document['value'],3);
  });
  test('匯出的復原檔重新解析後能復原一次中斷的交易',()async{
    final device=_Slots()..failSlot=2;
    PresetArchive? backup;
    try{await PresetTransaction(device).write({1:device.contents[2]!,2:device.contents[1]!},persistBackup:(value)async{backup=value;device.backupSaved=true;return 'original';});}on PresetWriteFailure{ /* 預期中斷，接著驗證復原。 */ }
    final reopened=PresetArchive.fromJson(jsonDecode(jsonEncode(backup!.toJson())) as Map<String,dynamic>);
    device.failSlot=null;
    await PresetTransaction(device).write({for(final e in reopened.slots.entries)e.key:PresetSnapshot(e.value)},persistBackup:(_)async=>'pre-restore');
    expect(device.contents[1]!.document['value'],1);expect(device.contents[2]!.document['value'],2);
  });
}
