import 'dart:typed_data';

import 'package:hive/hive.dart';

/// User-selected MP3s persisted in IndexedDB on web. A lazy box avoids loading
/// every track into memory. Files stay in this browser; nothing is uploaded.
class BrowserAudioStore {
  BrowserAudioStore._();
  static const boxName = 'imported_audio_bytes';

  static Future<LazyBox<Uint8List>> get _box async =>
      Hive.isBoxOpen(boxName)
          ? Hive.lazyBox<Uint8List>(boxName)
          : await Hive.openLazyBox<Uint8List>(boxName);

  static Future<bool> contains(String name) async =>
      (await _box).containsKey(name);

  static Future<Uint8List?> read(String name) async => (await _box).get(name);

  static Future<void> write(String name, Uint8List bytes) async =>
      (await _box).put(name, bytes);

  static Future<({int fileCount, int totalBytes})> stats() async {
    final box = await _box;
    var bytes = 0;
    for (final key in box.keys) {
      bytes += (await box.get(key))?.length ?? 0;
    }
    return (fileCount: box.length, totalBytes: bytes);
  }
}
