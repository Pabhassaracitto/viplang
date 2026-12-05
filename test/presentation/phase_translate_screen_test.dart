import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viplang/data/content/all_themes_registry.dart';
import 'package:viplang/presentation/screens/lesson/phases/phase_translate_screen.dart';

void main() {
  testWidgets('Offices Day 1 đoạn 3/3 hiển thị đầy đủ bản dịch', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final day = AllThemesRegistry.getLesson('theme_01_offices', 1)!;
    final phase = day.phases.firstWhere((p) => p.phaseTypeStr == 'translate');
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhaseTranslateScreen(
            phase: phase,
            onComplete: () => completed = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('👁️ Xem bản dịch'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Chưa đúng'));
      await tester.tap(find.text('Chưa đúng'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    expect(find.text('🇬🇧 Tiếng Anh - Đoạn 3/3'), findsOneWidget);
    expect(
      find.textContaining('these would tend to be more formal'),
      findsOneWidget,
    );
    await tester.tap(find.text('👁️ Xem bản dịch'));
    await tester.pumpAndSettle();

    final translation = find.textContaining(
      'Các thông báo này có xu hướng trang trọng hơn và do đó dễ hiểu hơn '
      'so với các cuộc hội thoại trực tiếp.',
    );
    expect(translation, findsOneWidget);
    await tester.ensureVisible(translation);
    expect(translation.hitTestable(), findsOneWidget);
    expect(
      tester.widget<Text>(translation).data,
      contains('truyền tải những tin tức quan trọng tới nhân viên.'),
    );
    expect(completed, isFalse);

    await tester.ensureVisible(find.text('Tôi dịch đúng!'));
    await tester.tap(find.text('Tôi dịch đúng!'));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
