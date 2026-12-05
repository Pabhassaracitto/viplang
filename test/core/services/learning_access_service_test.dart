import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:viplang/core/constants/app_constants.dart';
import 'package:viplang/core/services/learning_access_service.dart';

void main() {
  late Directory directory;
  final access = LearningAccessService.instance;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('viplang_learning_access');
    Hive.init(directory.path);
    await Hive.openBox(AppConstants.settingsBox);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('mặc định học tuần tự, mở khóa được lưu sau khi mở lại kho', () async {
    expect(access.isFreeStudyEnabled, isFalse);
    var notifications = 0;
    void onChanged() => notifications++;
    access.addListener(onChanged);
    addTearDown(() => access.removeListener(onChanged));

    await access.setFreeStudyEnabled(true);
    expect(access.isFreeStudyEnabled, isTrue);
    expect(notifications, 1);

    await Hive.box(AppConstants.settingsBox).close();
    await Hive.openBox(AppConstants.settingsBox);
    expect(access.isFreeStudyEnabled, isTrue);

    await access.setFreeStudyEnabled(false);
    expect(access.isFreeStudyEnabled, isFalse);
    expect(notifications, 2);
    // Only an access preference is written, not completion/XP or theme flags.
    expect(Hive.box(AppConstants.settingsBox).keys,
        [LearningAccessService.freeStudyKey]);
  });
}
