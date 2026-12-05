import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Keep sequential study the primary action; exceptions live in Settings.
Future<void> showLockedLessonDialog(BuildContext context) async {
  final openSettings = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Chưa mở khóa'),
      content: const Text(
        'Hãy hoàn thành bài trước để mở khóa tuần tự. Học theo lộ trình giúp '
        'xây nền tảng và ghi nhớ tốt hơn.\n\n'
        'Nếu cần học vượt cho mục đích đặc biệt, vào Cài đặt → Lộ trình học → '
        'Mở khóa học vượt (nâng cao) và xác nhận cảnh báo.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Vào Cài đặt'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Tiếp tục học tuần tự'),
        ),
      ],
    ),
  );
  if (openSettings == true && context.mounted) {
    await context.push('/settings');
  }
}
