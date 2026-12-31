import 'package:flutter/services.dart';

import 'ask_jarvis.dart';
import 'command_rules.dart';
import 'gemini_client.dart';
import 'jarvis_channel.dart';

/// Acts on what you say or type.
class Assistant {
  const Assistant({
    required this.jarvis,
    required this.playNews,
    required this.playDay,
    required this.questions,
    this.rules = const CommandRules(),
  });

  final JarvisChannel jarvis;
  final CommandRules rules;
  final AskJarvis questions;

  /// Get today's news or the day briefing and read it. The news replaces what
  /// is being read, and the day briefing goes in between.
  final Future<void> Function() playNews;
  final Future<void> Function() playDay;

  /// Pauses what is being read, so JARVIS can listen.
  Future<void> pause() => jarvis.control(const Command(CommandKind.pause));

  static final _anotherDay = RegExp(
    r'\b(?:tomorrow|yesterday|week|weekend|month|'
    r'(?:mon|tues|wednes|thurs|fri|satur|sun)days?)\b',
    caseSensitive: false,
  );

  /// Does what [text] asks, or answers it. Gives what to show on the screen, if
  /// anything.
  Future<String?> act(String text) async {
    await pause();
    final status = await jarvis.getStatus();
    final command = rules.match(
      text,
      sections: status.sections,
      current: status.section,
    );
    if (command == null) return _answer(() => questions.ask(text));
    final reply = await _run(command, status);
    return command.kind == CommandKind.myDay && _anotherDay.hasMatch(text)
        ? 'I can only look at today, so this is your day today.'
        : reply;
  }

  /// The answer, or why there is none, both spoken and shown.
  Future<String> _answer(Future<String> Function() ask) async {
    String answer;
    try {
      answer = await ask();
    } on GeminiException catch (e) {
      answer = e.message;
    }
    try {
      await jarvis.say(AskJarvis.sentences(answer));
    } on PlatformException {
      // The app has left the screen, or is getting the news. It's still shown.
    }
    return answer;
  }

  Future<String?> _run(Command command, JarvisStatus status) async {
    switch (command.kind) {
      case CommandKind.playNews:
        await jarvis.control(const Command(CommandKind.stop));
        await playNews();
      case CommandKind.myDay:
        await playDay();
      case CommandKind.tellMore:
        final story = command.story ?? status.story ?? status.lastStory;
        return _answer(() => questions.tellMore(story));
      default:
        if (!await jarvis.control(command)) {
          return 'Nothing is being read right now.';
        }
    }
    return null;
  }
}
