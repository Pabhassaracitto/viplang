import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viplang/core/services/tts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final spoken = <String>[];
  var outcome = 'speak.onComplete';
  var rejectSpeech = false;

  setUp(() {
    spoken.clear();
    outcome = 'speak.onComplete';
    rejectSpeech = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getVoices') return <dynamic>[];
      if (call.method == 'speak') {
        final args = call.arguments;
        spoken.add(args is Map ? args['text'] as String : args as String);
        if (rejectSpeech) return 0;
        // Simulate the engine callback, not just its initial success response.
        // ignore: deprecated_member_use
        await messenger.handlePlatformMessage(
          'flutter_tts',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(outcome, outcome == 'speak.onError' ? 'No voice' : null),
          ),
          (_) {},
        );
      }
      return 1;
    });
  });

  tearDown(() async {
    await TtsService.instance.stop();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('không có MP3 vẫn đọc hết nhiều đoạn bằng TTS', () async {
    final text = List.filled(30, 'This is an office announcement.').join(' ');
    expect(await TtsService.instance.speakLongText(text), isTrue);
    expect(spoken.length, greaterThan(1));
    expect(spoken.join(' '), text);
    expect(TtsService.instance.isSpeaking, isFalse);
  });

  test('lỗi engine không được tính là nghe xong và không đọc tiếp', () async {
    outcome = 'speak.onError';
    final text = List.filled(30, 'This is an office announcement.').join(' ');
    expect(await TtsService.instance.speakLongText(text), isFalse);
    expect(spoken, hasLength(1));
    expect(TtsService.instance.isSpeaking, isFalse);
  });

  test('engine từ chối phát không bị treo chờ completion', () async {
    rejectSpeech = true;
    expect(await TtsService.instance.speakLongText('Hello world.'), isFalse);
    expect(TtsService.instance.isSpeaking, isFalse);
  });

  test('hủy đọc không được tính là nghe xong', () async {
    outcome = 'speak.onCancel';
    expect(await TtsService.instance.speakLongText('Hello world.'), isFalse);
  });
}
