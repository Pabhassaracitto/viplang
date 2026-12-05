import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:viplang/core/services/browser_audio_store.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('viplang_browser_audio');
    Hive.init(directory.path);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('nhập, ghi đè, thống kê và đọc lại MP3 sau khi mở lại kho', () async {
    const name = 'theme01_track03.mp3';
    expect(await BrowserAudioStore.contains(name), isFalse);
    expect(await BrowserAudioStore.read(name), isNull);
    final first = Uint8List.fromList([73, 68, 51, 1, 2, 3]);
    await BrowserAudioStore.write(name, first);
    expect(await BrowserAudioStore.read(name), first);
    expect(await BrowserAudioStore.stats(), (fileCount: 1, totalBytes: 6));

    final replacement = Uint8List.fromList([73, 68, 51, 4]);
    await BrowserAudioStore.write(name, replacement);
    await Hive.lazyBox<Uint8List>(BrowserAudioStore.boxName).close();
    expect(await BrowserAudioStore.contains(name), isTrue);
    expect(await BrowserAudioStore.read(name), replacement);
    expect(await BrowserAudioStore.stats(), (fileCount: 1, totalBytes: 4));
  });
}
