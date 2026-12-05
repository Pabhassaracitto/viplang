import 'package:flutter/foundation.dart';

import 'hive_service.dart';

/// Manual exception to the recommended sequential path. Never changes progress
/// or the persisted isUnlocked flags earned by completing lessons.
class LearningAccessService extends ChangeNotifier {
  LearningAccessService._();
  static final instance = LearningAccessService._();
  static const freeStudyKey = 'free_study_enabled';

  bool get isFreeStudyEnabled =>
      HiveService.settingsBox.get(freeStudyKey, defaultValue: false) == true;

  Future<void> setFreeStudyEnabled(bool enabled) async {
    await HiveService.settingsBox.put(freeStudyKey, enabled);
    notifyListeners();
  }
}
