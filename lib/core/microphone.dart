import 'dart:async';

import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Why nothing was heard. [message] is shown on screen as it is.
class MicrophoneException implements Exception {
  const MicrophoneException(this.message);

  final String message;
}

/// Listens once at a time, with the phone's own speech recognition.
class Microphone {
  static const _nothingHeard = MicrophoneException("I didn't hear anything.");

  /// A little longer than Android listens, in case it never answers.
  static const _limit = Duration(seconds: 25);

  final _speech = SpeechToText();
  Completer<String>? _heard;
  void Function(String words)? _onPartial;

  /// Gives what you said. The first time, Android asks for the permission.
  /// [onPartial] gets the words as they come in.
  Future<String> listen({void Function(String words)? onPartial}) async {
    await _prepare();
    final heard = _heard = Completer<String>();
    _onPartial = onPartial;
    try {
      await _speech.listen(
        onResult: _onResult,
        listenOptions: SpeechListenOptions(
          cancelOnError: true,
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 5),
        ),
      );
      return await heard.future.timeout(
        _limit,
        onTimeout: () => throw _nothingHeard,
      );
    } on ListenFailedException {
      throw const MicrophoneException("The speech recognition didn't start.");
    } finally {
      _heard = null;
      if (_speech.isListening) await _speech.cancel();
    }
  }

  /// Stops listening without a result.
  Future<void> cancel() async {
    _fail(_nothingHeard);
    if (_speech.isListening) await _speech.cancel();
  }

  Future<void> _prepare() async {
    try {
      final allowed = await _speech.initialize(
        // Otherwise it also asks for the Bluetooth permission.
        options: [SpeechToText.androidNoBluetooth],
      );
      if (allowed) {
        // Not given above, because the plugin is shared by the whole app and
        // only takes them there the first time.
        _speech
          ..errorListener = _onError
          ..statusListener = _onStatus;
        return;
      }
    } on PlatformException {
      throw const MicrophoneException(
        'This phone has no speech recognition. You can type instead.',
      );
    }
    throw const MicrophoneException(
      "JARVIS may not use the microphone. Allow it in the phone's settings, "
      'or type instead.',
    );
  }

  void _onResult(SpeechRecognitionResult result) {
    if (!result.finalResult) return _onPartial?.call(result.recognizedWords);
    if (result.recognizedWords.trim().isEmpty) return _fail(_nothingHeard);
    final heard = _heard;
    if (heard != null && !heard.isCompleted) {
      heard.complete(result.recognizedWords);
    }
  }

  void _onStatus(String status) {
    if (status == SpeechToText.doneStatus) _fail(_nothingHeard);
  }

  void _onError(SpeechRecognitionError error) => _fail(switch (error.errorMsg) {
    'error_no_match' || 'error_speech_timeout' => _nothingHeard,
    'error_network' || 'error_network_timeout' => const MicrophoneException(
      'The speech recognition needs an internet connection.',
    ),
    final code => MicrophoneException('Speech recognition failed ($code).'),
  });

  void _fail(MicrophoneException problem) {
    final heard = _heard;
    if (heard != null && !heard.isCompleted) heard.completeError(problem);
  }
}
