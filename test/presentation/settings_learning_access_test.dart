import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:viplang/core/constants/app_constants.dart';
import 'package:viplang/core/services/download_service.dart';
import 'package:viplang/core/services/learning_access_service.dart';
import 'package:viplang/data/models/theme_model.dart';
import 'package:viplang/data/models/user_progress_model.dart';
import 'package:viplang/presentation/blocs/theme_bloc/theme_bloc.dart';
import 'package:viplang/presentation/screens/settings/settings_screen.dart';

void main() {
  late Directory directory;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('viplang_settings_test');
    Hive.init(directory.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ThemeModelAdapter());
    if (!Hive.isAdapterRegistered(6)) Hive.registerAdapter(UserGoalAdapter());
    if (!Hive.isAdapterRegistered(7)) {
      Hive.registerAdapter(UserProgressModelAdapter());
    }
    await Hive.openBox(AppConstants.settingsBox);
    await Hive.openBox<ThemeModel>(AppConstants.themeBox);
    await Hive.openBox<UserProgressModel>(AppConstants.progressBox);
    DownloadService.instance.debugLocalPath = directory.path;
  });

  tearDown(() async {
    DownloadService.instance.debugLocalPath = null;
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets('học vượt cần xác nhận và có lựa chọn nhập file hoặc thư mục', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bloc = ThemeBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(MaterialApp(
      home: BlocProvider.value(value: bloc, child: const SettingsScreen()),
    ));
    await tester.pumpAndSettle();
    final unlock = find.text('Mở khóa học vượt (nâng cao)');
    await tester.ensureVisible(unlock);
    await tester.tap(unlock);
    await tester.pumpAndSettle();

    final confirm = find.widgetWithText(OutlinedButton, 'Xác nhận mở khóa');
    expect(tester.widget<OutlinedButton>(confirm).onPressed, isNull);
    expect(LearningAccessService.instance.isFreeStudyEnabled, isFalse);
    await tester.tap(find.text('Giữ học tuần tự'));
    await tester.pumpAndSettle();
    expect(LearningAccessService.instance.isFreeStudyEnabled, isFalse);

    await tester.tap(unlock);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(confirm).onPressed, isNotNull);
    // The UI test covers the confirmation contract without waiting for real
    // disk I/O inside Flutter's fake clock. Persistence/on/off is independently
    // exercised by learning_access_service_test.dart using the real async zone.
    await tester.tap(find.text('Giữ học tuần tự'));
    await tester.pumpAndSettle();
    expect(LearningAccessService.instance.isFreeStudyEnabled, isFalse);
    expect(Hive.box<UserProgressModel>(AppConstants.progressBox).isEmpty, isTrue);
    expect(unlock, findsOneWidget);
    final importAudio = find.text('Nhập MP3 có sẵn từ máy');
    await tester.ensureVisible(importAudio);
    await tester.tap(importAudio);
    await tester.pumpAndSettle();
    expect(find.text('Chọn file MP3…'), findsOneWidget);
    expect(find.text('Chọn thư mục chứa MP3…'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
