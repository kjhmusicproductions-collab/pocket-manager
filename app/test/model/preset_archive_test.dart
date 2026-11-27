import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/preset_archive.dart';
import 'package:sonicmaster/model/preset_setlist.dart';
void main(){
  test('備份實際 JSON round trip 與資料完整性檢查',(){
    final archive=PresetArchive(deviceModel:'pocketMaster',slots:{1:{'presetName':'Clean','modules':{'NR':{'enabled':true}}},50:{'presetName':'Lead'}});
    final bytes=utf8.encode(jsonEncode(archive.toJson()));
    final reopened=PresetArchive.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String,dynamic>);
    expect(reopened.slots,archive.slots);
    final broken=archive.toJson();(broken['slots'] as Map)['1']['presetName']='changed';
    expect(()=>PresetArchive.fromJson(broken),throwsFormatException);
  });
  test('checksum 與 JSON key 次序無關，但數值不同就失敗',(){
    expect(presetChecksum({'a':1,'b':2}),presetChecksum({'b':2,'a':1}));
    expect(presetChecksum({'a':1}),isNot(presetChecksum({'a':2})));
  });
  test('Active range 順向反向循環，也能跳過未使用槽位',(){
    final slots=parsePresetSetlist('1-10');
    expect(nextSetlistSlot(slots,10),1);expect(nextSetlistSlot(slots,1,previous:true),10);
    expect(nextSetlistSlot([1,3,7],3),7);expect(nextSetlistSlot([1,3,7],7),1);
    expect(()=>parsePresetSetlist('1,1'),throwsFormatException);
    expect(()=>parsePresetSetlist('0-5'),throwsFormatException);
    expect(()=>parsePresetSetlist('1-51'),throwsFormatException);
  });
}
