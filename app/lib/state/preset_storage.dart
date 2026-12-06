import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/preset_archive.dart';

final presetStorageProvider = FutureProvider<PresetStorage>(
  (_) async => PresetStorage(await SharedPreferences.getInstance()),
);

/// library 和 recovery 都是本機資料。寫入失敗或損壞不可假裝成空資料庫。
class PresetStorage {
  PresetStorage(this.preferences);
  final SharedPreferences preferences;
  static const key = 'tonedock.preset-storage.v1';
  Future<void> _gate = Future.value();

  Map<String, dynamic> read() {
    final encoded = preferences.getString(key);
    if (encoded == null) {
      return {
        'version': 1,
        'library': <dynamic>[],
        'recovery': <dynamic>[],
        'setlist': List.generate(10, (i) => i + 1),
      };
    }
    final doc = jsonDecode(encoded) as Map<String, dynamic>;
    if (doc['version'] != 1 ||
        doc['library'] is! List ||
        doc['recovery'] is! List) {
      throw const FormatException(
        'Local preset storage is damaged. Export recovery before resetting.',
      );
    }
    return doc;
  }

  Future<void> update(void Function(Map<String, dynamic>) change) {
    final result = _gate.then((_) async {
      final state = read();
      change(state);
      final encoded = jsonEncode(state);
      if (!await preferences.setString(key, encoded) ||
          preferences.getString(key) != encoded) {
        throw StateError(
          'Local backup could not be persisted; hardware write cancelled',
        );
      }
    });
    _gate = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<String> journal(PresetArchive backup) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final document = backup.toJson();
    PresetArchive.fromJson(document);
    await update((state) {
      final entries = (state['recovery'] as List).cast<dynamic>();
      state['recovery'] = [
        {
          'id': id,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'backup': document,
        },
        ...entries,
      ].take(3).toList();
    });
    return id;
  }

  Future<String> journalCfw(Map<String, dynamic> backup) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    await update((state) {
      state['cfwRecovery'] = [
        {'id': id, 'backup': backup},
        ...?state['cfwRecovery'] as List?,
      ].take(3).toList();
    });
    return id;
  }

  Future<void> addLibrary(Map<String, dynamic> preset) => update((state) {
    final entries = (state['library'] as List).cast<dynamic>();
    state['library'] = [
      {
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'preset': preset,
      },
      ...entries,
    ];
  });
  Future<void> deleteLibrary(String id) => update((state) {
    state['library'] = (state['library'] as List)
        .where((e) => e['id'] != id)
        .toList();
  });
  Future<void> setSetlist(List<int> slots) => update((state) {
    if (slots.isEmpty ||
        slots.toSet().length != slots.length ||
        slots.any((n) => n < 1 || n > 50)) {
      throw const FormatException('Use distinct User slots 1–50');
    }
    state['setlist'] = slots;
    state['useSetlist'] = true;
  });
}
