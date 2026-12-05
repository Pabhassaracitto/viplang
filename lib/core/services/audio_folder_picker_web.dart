import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'audio_import_service.dart';

/// Browser-granted access to the selected directory only; reads MP3s lazily.
/// No absolute filesystem path is exposed by browsers.
Future<List<ImportSource>> pickBrowserAudioFolder() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = true
    ..accept = '.mp3'
    ..setAttribute('webkitdirectory', '')
    ..style.display = 'none';
  final done = Completer<List<ImportSource>>();
  Timer? focusTimer;

  void finish() {
    if (done.isCompleted) return;
    final files = input.files;
    final sources = <ImportSource>[];
    if (files != null) {
      for (var i = 0; i < files.length; i++) {
        final file = files.item(i)!;
        if (!file.name.toLowerCase().endsWith('.mp3')) continue;
        sources.add(ImportSource(
          name: file.name,
          readBytes: () async => (await file.arrayBuffer().toDart)
              .toDart
              .asUint8List(),
        ));
      }
    }
    done.complete(sources);
  }

  final onChange = ((web.Event _) => finish()).toJS;
  final onCancel = ((web.Event _) => finish()).toJS;
  // Older browsers do not dispatch the input's cancel event.
  final onFocus = ((web.Event _) {
    focusTimer?.cancel();
    focusTimer = Timer(const Duration(seconds: 1), finish);
  }).toJS;
  input.addEventListener('change', onChange);
  input.addEventListener('cancel', onCancel);
  web.window.addEventListener('focus', onFocus);
  web.document.body!.appendChild(input);
  try {
    input.click();
    return await done.future;
  } finally {
    focusTimer?.cancel();
    web.window.removeEventListener('focus', onFocus);
    input.remove();
  }
}
