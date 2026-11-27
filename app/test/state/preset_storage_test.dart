import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonicmaster/model/preset_archive.dart';
import 'package:sonicmaster/state/preset_storage.dart';
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  test('Library、備份和 setlist 可重新開啟，刪除 local copy 不動備份',()async{
    final prefs=await SharedPreferences.getInstance();final storage=PresetStorage(prefs);
    await storage.addLibrary({'presetName':'Clean'});
    await storage.journal(PresetArchive(deviceModel:'pocketMaster',slots:{1:{'presetName':'Original'}}));
    await storage.setSetlist([1,3,7]);
    final reopened=PresetStorage(prefs);final doc=reopened.read();
    expect(doc['setlist'],[1,3,7]);expect(doc['useSetlist'],isTrue);expect(doc['recovery'],hasLength(1));
    await reopened.deleteLibrary(doc['library'][0]['id'] as String);
    expect(reopened.read()['library'],isEmpty);expect(reopened.read()['recovery'],hasLength(1));
  });
  test('損壞的本機資料不能被當成空 Library 覆蓋',()async{
    final prefs=await SharedPreferences.getInstance();await prefs.setString(PresetStorage.key,'broken');
    final storage=PresetStorage(prefs);
    expect(storage.read,throwsFormatException);
    await expectLater(storage.addLibrary({'presetName':'new'}),throwsFormatException);
    expect(prefs.getString(PresetStorage.key),'broken');
  });
}
