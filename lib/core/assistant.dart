import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ask_jarvis.dart';
import 'clock.dart';
import 'command_rules.dart';
import 'gemini_client.dart';
import 'jarvis_channel.dart';

/// Acts on what you say or type.
class Assistant {
  Assistant({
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

  /// A new schedule that was said back to you. Only a yes saves it.
  ({String firstCheck, List<int> days, String words})? _proposal;

  bool get waitsForYes => _proposal != null;

  static final _anotherDay = RegExp(
    r'\b(?:tomorrow|yesterday|week|weekend|month|'
    r'(?:mon|tues|wednes|thurs|fri|satur|sun)days?)\b',
    caseSensitive: false,
  );

  /// Does what [text] asks, or answers it. Gives what to show on the screen, if
  /// anything.
  Future<String?> act(String text) async {
    await pause();
    final proposal = _proposal;
    // Anything but a yes leaves the schedule as it is.
    _proposal = null;
    if (proposal != null) {
      switch (CommandRules.yesOrNo(text)) {
        case true:
          return _save(proposal);
        case false:
          return _say('OK, nothing has changed.');
        case null:
      }
    }
    final status = await jarvis.getStatus();
    final command = rules.match(
      text,
      sections: status.sections,
      current: status.section,
    );
    if (command != null) return _run(command, status, text);
    final Decision decision;
    try {
      decision = await questions.decide(text, status);
    } on GeminiException catch (e) {
      return _say(e.message);
    }
    return switch (decision) {
      Reply(text: final answer) => _say(answer),
      Act(:final command) => _run(command, status, text),
      NewSchedule() => _propose(
        text,
        decision.firstCheck ?? proposal?.firstCheck ?? status.firstCheck,
        decision.days ?? proposal?.days ?? status.days,
        status,
      ),
    };
  }

  /// Says a new schedule back. Kotlin checks it and knows when it would start.
  Future<String> _propose(
    String text,
    String firstCheck,
    List<int> days,
    JarvisStatus status,
  ) async {
    final when = '${daysInWords(days)} at ${amPm(firstCheck)}';
    if (firstCheck == status.firstCheck &&
        setEquals({...days}, {...status.days})) {
      return _say('Nothing to change. It already is: $when.');
    }
    final DateTime start;
    try {
      start = await jarvis.previewSchedule(firstCheck, days);
    } on PlatformException catch (e) {
      return _say('${e.message ?? e.code}.');
    }
    final words = '$when, starting ${startDay(start, DateTime.now())}.';
    _proposal = (firstCheck: firstCheck, days: days, words: words);
    final question = '$words Should I save it?';
    questions.remember(text, question);
    return _say(question);
  }

  Future<String> _save(
    ({String firstCheck, List<int> days, String words}) proposal,
  ) async {
    try {
      await jarvis.saveSchedule(proposal.firstCheck, proposal.days);
    } on PlatformException catch (e) {
      return _say('${e.message ?? e.code}.');
    }
    final isOn = (await jarvis.getStatus()).morningOn;
    return _say(
      isOn
          ? 'Saved. ${proposal.words}'
          : 'Saved, but the morning brief is switched off. '
                'You can turn it on in the app.',
    );
  }

  /// Speaks [text], and gives it back to show it.
  Future<String> _say(String text) async {
    try {
      await jarvis.say(AskJarvis.sentences(text));
    } on PlatformException {
      // The app has left the screen, or is getting the news. It's still shown.
    }
    return text;
  }

  Future<String?> _run(
    Command command,
    JarvisStatus status,
    String text,
  ) async {
    switch (command.kind) {
      case CommandKind.playNews:
        await jarvis.control(const Command(CommandKind.stop));
        await playNews();
      case CommandKind.myDay:
        await playDay();
        if (_anotherDay.hasMatch(text)) {
          return 'I can only look at today, so this is your day today.';
        }
      case CommandKind.tellMore:
        final story = command.story ?? status.story ?? status.lastStory;
        try {
          return await _say(await questions.tellMore(story));
        } on GeminiException catch (e) {
          return _say(e.message);
        }
      default:
        if (!await jarvis.control(command)) {
          return 'Nothing is being read right now.';
        }
    }
    return null;
  }
}
