import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/microphone.dart';

/// The microphone against a fake of the plugin's Android side. The plugin keeps
/// its state for the whole app, so the order of the tests matters: before the
/// permission, then after.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late Object? Function() initialize;

  /// What Android sends after it starts listening.
  late List<(String, String)> events;

  Future<void> send((String, String) event) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(event.$1, event.$2)),
    (_) {},
  );

  (String, String) words(String text, {required bool last}) => (
    'textRecognition',
    jsonEncode({
      'alternates': [
        {'recognizedWords': text, 'confidence': 0.9},
      ],
      'finalResult': last,
      'resultType': last ? 2 : 0,
    }),
  );
  (String, String) error(String code) =>
      ('notifyError', jsonEncode({'errorMsg': code, 'permanent': true}));

  setUp(() {
    calls = [];
    events = [];
    initialize = () => true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'initialize') return initialize();
      if (call.method == 'listen') {
        Future(() async {
          for (final event in events) {
            await send(event);
          }
        });
      }
      return true;
    });
  });

  Matcher failsWith(String text) => throwsA(
    isA<MicrophoneException>().having((e) => e.message, 'm', contains(text)),
  );

  test('no permission and no speech recognition are explained', () async {
    initialize = () => false;
    await expectLater(Microphone().listen(), failsWith('may not use'));
    initialize = () => throw PlatformException(code: 'recognizerNotAvailable');
    await expectLater(Microphone().listen(), failsWith('no speech recogn'));
    expect(calls, isNot(contains('listen')));
  });

  test('gives the final words, and shows the others on the way', () async {
    events = [
      ('notifyStatus', 'listening'),
      words('skip', last: false),
      words('skip to finance', last: true),
      ('notifyStatus', 'done'),
    ];
    final partial = <String>[];
    expect(
      await Microphone().listen(onPartial: partial.add),
      'skip to finance',
    );
    expect(partial, ['skip']);
  });

  test('silence and errors are explained', () async {
    for (final (code, message) in [
      ('error_no_match', "didn't hear"),
      ('error_speech_timeout', "didn't hear"),
      ('error_network', 'internet'),
      ('error_audio_error', 'error_audio_error'),
    ]) {
      events = [('notifyStatus', 'listening'), error(code)];
      await expectLater(Microphone().listen(), failsWith(message));
    }
    events = [('notifyStatus', 'doneNoResult')];
    await expectLater(Microphone().listen(), failsWith("didn't hear"));
  });
}
