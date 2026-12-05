import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:viplang/presentation/widgets/locked_lesson_dialog.dart';

void main() {
  testWidgets('bài khóa ưu tiên học tuần tự và có đường vào Cài đặt', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: TextButton(
            onPressed: () => showLockedLessonDialog(context),
            child: const Text('Chọn bài khóa'),
          ),
        ),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, __) => const Scaffold(body: Text('Cài đặt kiểm thử')),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn bài khóa'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cài đặt → Lộ trình học'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Tiếp tục học tuần tự'), findsOneWidget);
    await tester.tap(find.text('Tiếp tục học tuần tự'));
    await tester.pumpAndSettle();
    expect(find.text('Cài đặt kiểm thử'), findsNothing);

    await tester.tap(find.text('Chọn bài khóa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vào Cài đặt'));
    await tester.pumpAndSettle();
    expect(find.text('Cài đặt kiểm thử'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
