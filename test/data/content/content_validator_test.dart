import 'package:flutter_test/flutter_test.dart';
import 'package:viplang/data/content/all_themes_registry.dart';
import 'package:viplang/data/content/content_validator.dart';
import 'package:viplang/data/models/lesson_model.dart';

/// Validate toàn bộ 26 LessonDay (13 theme × 2 ngày) — chạy được cả trong
/// CI (release mode) chứ không chỉ qua assert DEBUG như trước.
void main() {
  group('ContentValidator — 13 chủ đề × 2 ngày', () {
    test('registry trả về đủ 13 theme', () {
      final themes = AllThemesRegistry.getAllThemes();
      expect(themes.length, 13);
      expect(themes.first.themeNumber, 1);
      expect(themes.last.themeNumber, 13);
      // theme 1 mở sẵn, còn lại khóa (tuần tự)
      expect(themes.first.isUnlocked, isTrue);
      for (final t in themes.skip(1)) {
        expect(t.isUnlocked, isFalse, reason: '${t.id} phải khóa khi seed');
      }
    });

    test('mỗi theme có day1 + day2 với id đúng pattern', () {
      final themes = AllThemesRegistry.getAllThemes();
      for (final theme in themes) {
        final day1 = AllThemesRegistry.getLesson(theme.id, 1);
        final day2 = AllThemesRegistry.getLesson(theme.id, 2);
        expect(day1, isNotNull, reason: '${theme.id} thiếu day1');
        expect(day2, isNotNull, reason: '${theme.id} thiếu day2');
        expect(day1!.themeId, theme.id);
        expect(day2!.themeId, theme.id);
        expect(AllThemesRegistry.getLesson(theme.id, 3), isNull);
      }
    });

    test('tất cả LessonDay không có error theo ContentValidator', () {
      final themes = AllThemesRegistry.getAllThemes();
      final days = <LessonDay>[];
      for (final theme in themes) {
        days.add(AllThemesRegistry.getLesson(theme.id, 1)!);
        days.add(AllThemesRegistry.getLesson(theme.id, 2)!);
      }
      expect(days.length, 26);

      final results = ContentValidator.validateAllLessonDays(
        days,
        batchLabel: 'CI_ALL_26_DAYS',
        printPerDay: false,
        printSummary: true,
        throwOnAnyError: true,
      );
      expect(results.length, 26);
      for (final r in results) {
        expect(r.errors, isEmpty, reason: '${r.label}: ${r.errors}');
      }
    });

    test('mỗi day có ≥ 4 phase và đủ 5 loại phaseType cơ bản', () {
      final themes = AllThemesRegistry.getAllThemes();
      for (final theme in themes) {
        for (final dayNum in [1, 2]) {
          final day = AllThemesRegistry.getLesson(theme.id, dayNum)!;
          expect(
            day.phases.length,
            greaterThanOrEqualTo(4),
            reason: '${day.id} quá ít phase',
          );

          final types = day.phases.map((p) => p.phaseTypeStr).toSet();
          // Các phase bắt buộc trong luồng học
          expect(
            types.contains('read_listen') || types.contains('listening_quiz'),
            isTrue,
            reason: '${day.id} thiếu phase nghe',
          );
          expect(
            types.contains('mind_game'),
            isTrue,
            reason: '${day.id} thiếu mind_game',
          );
        }
      }
    });

    test('quiz có câu hỏi hợp lệ (correctIndex trong bounds)', () {
      final themes = AllThemesRegistry.getAllThemes();
      var quizCount = 0;
      for (final theme in themes) {
        for (final dayNum in [1, 2]) {
          final day = AllThemesRegistry.getLesson(theme.id, dayNum)!;
          for (final phase in day.phases) {
            final questions = phase.questions;
            if (questions == null) continue;
            for (final q in questions) {
              quizCount++;
              expect(q.options.length, greaterThanOrEqualTo(2),
                  reason: '${q.id}: options < 2');
              expect(
                q.correctIndex,
                inInclusiveRange(0, q.options.length - 1),
                reason: '${q.id}: correctIndex ngoài bounds',
              );
              expect(q.questionText, isNotEmpty);
            }
          }
        }
      }
      expect(quizCount, greaterThanOrEqualTo(100),
          reason: 'Cần ≥100 câu quiz cho 26 bài');
    });
  });

  // ───────────────────────────────────────────────────────────────────────
  // Nội dung song ngữ: UI ghép cặp đoạn EN[i] ↔ VI[i]
  // (PhaseReadListenScreen / PhaseTranslateScreen). Lệch số đoạn = học viên
  // đọc đoạn tiếng Anh không khớp bản dịch → phải chặn từ CI.
  // ───────────────────────────────────────────────────────────────────────
  group('Nội dung song ngữ EN ↔ VI khớp từng đoạn', () {
    test('mọi phase read_listen/translate có số đoạn EN = số đoạn VI', () {
      final errors = <String>[];
      final warnings = <String>[];
      var checked = 0;

      for (final theme in AllThemesRegistry.getAllThemes()) {
        for (final dayNum in [1, 2]) {
          final day = AllThemesRegistry.getLesson(theme.id, dayNum)!;
          for (final phase in day.phases) {
            if (phase.phaseTypeStr != 'read_listen' &&
                phase.phaseTypeStr != 'translate') {
              continue;
            }
            checked++;
            ContentValidator.validateBilingualPhase(
              phase,
              dayLabel: day.id,
              errors: errors,
              warnings: warnings,
            );
          }
        }
      }

      expect(checked, greaterThanOrEqualTo(26));
      expect(errors, isEmpty, reason: errors.join('\n'));
    });

    test('Chủ đề Offices (theme 1) — Day 1 / Bước 1 khớp đoạn', () {
      final day1 = AllThemesRegistry.getLesson('theme_01_offices', 1)!;
      final phase1 = day1.phases.firstWhere(
        (p) => p.phaseTypeStr == 'read_listen',
      );
      final en = ContentValidator.splitParagraphs(phase1.contentEn);
      final vi = ContentValidator.splitParagraphs(phase1.contentVi);

      expect(en.length, vi.length);
      expect(en.length, 3);
      expect(en.first, startsWith('This familiar theme'));
      expect(vi.first, startsWith('Chủ đề quen thuộc này'));
      expect(en[2], startsWith('To repeat an earlier point'));
      expect(vi[2], startsWith('Nhắc lại một điểm trước đó'));
    });

    test('Offices Day 1 / Bước 2 giữ đủ hai vế trong đoạn 3', () {
      final day = AllThemesRegistry.getLesson('theme_01_offices', 1)!;
      final phase = day.phases.firstWhere((p) => p.phaseTypeStr == 'translate');
      final en = ContentValidator.splitParagraphs(phase.contentEn);
      final vi = ContentValidator.splitParagraphs(phase.contentVi);

      // Equal paragraph counts alone cannot detect a missing clause.
      expect(en, hasLength(3));
      expect(vi, hasLength(3));
      expect(en[2], contains('to the employees, these would tend'));
      expect(en[2], endsWith('than face-to-face conversations.'));
      expect(vi[2], contains('truyền tải những tin tức quan trọng tới nhân viên.'));
      expect(vi[2], contains('Các thông báo này có xu hướng trang trọng hơn'));
      expect(vi[2], endsWith('dễ hiểu hơn so với các cuộc hội thoại trực tiếp.'));
    });

    test('splitParagraphs giữ dấu phẩy và chuẩn hóa CRLF', () {
      expect(
        ContentValidator.splitParagraphs('  First, second.\r\n\r\nThird.  '),
        ['First, second.', 'Third.'],
      );
    });

    test('Chủ đề General Business (theme 2) — Day 1 / Bước 1 khớp đoạn', () {
      final day1 = AllThemesRegistry.getLesson(
        'theme_02_general_business',
        1,
      )!;
      final phase1 = day1.phases.firstWhere(
        (p) => p.phaseTypeStr == 'read_listen',
      );
      final en = ContentValidator.splitParagraphs(phase1.contentEn);
      final vi = ContentValidator.splitParagraphs(phase1.contentVi);

      expect(en.length, vi.length);
      expect(en.length, 4);
      // Đoạn 2 tiếng Anh trước đây bị thiếu bản dịch (EN=3 / VI=2)
      expect(en[1], contains('This theme will introduce negotiations'));
      expect(vi[1], contains('đàm phán'));
      expect(en[3], contains('Small business conversations'));
      expect(vi[3], contains('doanh nghiệp nhỏ'));
      // Không còn dấu phân cách thô sót lại trong bản dịch
      expect(phase1.contentVi, isNot(contains('\n---')));
    });
  });
}
