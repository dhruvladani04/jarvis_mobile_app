import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jarvis/core/ask_jarvis.dart';
import 'package:jarvis/core/assistant.dart';
import 'package:jarvis/core/clock.dart';
import 'package:jarvis/core/command_rules.dart';
import 'package:jarvis/core/gemini_client.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';

class FakeStore extends ScriptStore {
  const FakeStore();

  @override
  Future<({String date, List<StoryDetails> stories})?> savedStories() async => (
    date: '2026-12-31',
    stories: [
      for (var i = 1; i <= 5; i++)
        StoryDetails(number: i, section: 'Finance', title: 'Story $i'),
    ],
  );
}

class FakeJarvis extends JarvisChannel {
  final done = <String>[];
  final said = <String>[];
  String? key = 'key';
  bool playing = true;
  bool morningOn = true;
  String firstCheck = '09:30';
  List<int> days = [1, 2, 3, 4, 5, 6, 7];

  @override
  Future<String?> getGeminiKey() async => key;

  @override
  Future<void> say(List<String> sentences) async =>
      said.add(sentences.join(' '));

  @override
  Future<bool> control(Command command) async {
    if (command.kind != CommandKind.pause) {
      done.add([command.kind.name, ?command.section].join(' '));
    }
    return playing;
  }

  /// With the limits of BriefSchedule.kt.
  @override
  Future<DateTime> previewSchedule(String firstCheck, List<int> days) async {
    if (firstCheck.compareTo('05:00') < 0 ||
        firstCheck.compareTo('18:00') > 0) {
      throw PlatformException(
        code: 'bad_schedule',
        message: 'Choose a time from 5:00 AM to 6:00 PM',
      );
    }
    return DateTime.now().add(const Duration(days: 1));
  }

  @override
  Future<void> saveSchedule(String firstCheck, List<int> days) async {
    done.add('save $firstCheck $days');
    this.firstCheck = firstCheck;
    this.days = days;
  }

  @override
  Future<JarvisStatus> getStatus() async => JarvisStatus.fromMap({
    'firstCheck': firstCheck,
    'aloudUntil': '10:30',
    'lastCheckAt': '14:00',
    'days': days,
    'morningOn': morningOn,
    if (playing) ...{
      'session': 'paused',
      'section': 'Finance',
      'story': 4,
      'sections': ['Tech', 'Finance', 'Geopolitics', 'My day'],
    },
  });
}

void main() {
  late FakeJarvis jarvis;
  late List<http.Request> requests;
  late Map<String, Object?> decision;
  late Assistant assistant;

  setUp(() {
    jarvis = FakeJarvis();
    requests = [];
    assistant = Assistant(
      jarvis: jarvis,
      playNews: () async => jarvis.done.add('playNews'),
      playDay: () async => jarvis.done.add('playDay'),
      questions: AskJarvis(
        jarvis: jarvis,
        store: const FakeStore(),
        gemini: GeminiClient(
          client: MockClient((request) async {
            requests.add(request);
            return http.Response(
              jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': jsonEncode(decision)},
                      ],
                    },
                    'finishReason': 'STOP',
                  },
                ],
              }),
              200,
            );
          }),
        ),
      ),
    );
  });

  /// Says [text], with Gemini deciding on [json].
  Future<String?> say(String text, [Map<String, Object?>? json]) {
    decision = json ?? {'action': 'unclear', 'text': 'Not expected?'};
    return assistant.act(text);
  }

  // The 30 phrases: what you say, what Gemini makes of it, and what JARVIS
  // does, or says if it starts with a quote.
  const skipOnly = '"I can only skip the section that is being read';
  const phrases = <(String, Map<String, Object?>, String)>[
    (
      'I am bored of the markets',
      {'action': 'skip_section', 'section': 'Finance'},
      'skipTo Geopolitics',
    ),
    (
      'could we leave out the politics today',
      {'action': 'skip_section', 'section': 'Geopolitics'},
      skipOnly,
    ),
    (
      'go straight to the part about wars',
      {'action': 'skip_to', 'section': 'Geopolitics'},
      'skipTo Geopolitics',
    ),
    (
      'I only care about gadgets',
      {'action': 'skip_to', 'section': 'Tech'},
      'skipTo Tech',
    ),
    ('I have heard this one already', {'action': 'next'}, 'next'),
    ('boring, what else is there', {'action': 'next'}, 'next'),
    ('sorry I was not listening', {'action': 'repeat'}, 'repeat'),
    ('could you run that by me again', {'action': 'repeat'}, 'repeat'),
    ('let it keep running', {'action': 'resume'}, 'resume'),
    ('back to where we were', {'action': 'resume'}, 'resume'),
    ('that will be all for this morning', {'action': 'stop'}, 'stop'),
    ('I have to leave, finish up', {'action': 'stop'}, 'stop'),
    ('start the whole brief over', {'action': 'play_news'}, 'playNews'),
    ('catch me up on the world', {'action': 'play_news'}, 'playNews'),
    ('anything I should prepare for today', {'action': 'my_day'}, 'playDay'),
    ('should I dress warmly', {'action': 'my_day'}, 'playDay'),
    (
      'tell me more about the thing with the Fed',
      {'action': 'tell_more', 'story': 2},
      '"I only have the headline and summary. Story 2.',
    ),
    (
      'I did not get this story at all',
      {'action': 'tell_more'},
      '"I only have the headline and summary. Story 4.',
    ),
    (
      'start at 8 tomorrow',
      {'action': 'set_schedule', 'time': '08:00'},
      '"Every day at 8:00 AM, starting tomorrow. Should I save it?',
    ),
    (
      'no news on Sundays',
      {
        'action': 'set_schedule',
        'days': [1, 2, 3, 4, 5, 6],
      },
      '"Every day except Sunday at 9:30 AM, starting tomorrow. Should I',
    ),
    (
      'wake me with the news at quarter past seven on weekdays',
      {
        'action': 'set_schedule',
        'time': '07:15',
        'days': [5, 4, 3, 2, 1, 1],
      },
      '"Monday to Friday at 7:15 AM, starting tomorrow. Should I save it?',
    ),
    (
      'just Mondays, Wednesdays and Saturdays please',
      {
        'action': 'set_schedule',
        'days': [1, 3, 6],
      },
      '"Monday, Wednesday and Saturday at 9:30 AM, starting tomorrow.',
    ),
    (
      'only tomorrow do it an hour later',
      {'action': 'set_schedule', 'time': '10:30', 'one_day_only': true},
      '"I can\'t change a single day only.',
    ),
    (
      'I want the news at 4 in the morning',
      {'action': 'set_schedule', 'time': '04:00'},
      '"Choose a time from 5:00 AM to 6:00 PM.',
    ),
    (
      'have it ready at half past nine',
      {'action': 'set_schedule', 'time': '09:30'},
      '"Nothing to change. It already is: Every day at 9:30 AM.',
    ),
    (
      'change the time',
      {'action': 'unclear', 'text': 'To what time?'},
      '"To what time?',
    ),
    (
      'make it better',
      {'action': 'unclear'},
      '"I didn\'t get that. Could you say it in another way?',
    ),
    (
      'why do interest rates matter',
      {'action': 'answer', 'text': 'They make loans dearer.'},
      '"They make loans dearer.',
    ),
    (
      'what is the capital of Peru',
      {'action': 'answer', 'text': '**Lima**.'},
      '"Lima.',
    ),
    (
      'use another voice',
      {'action': 'answer', 'text': 'You can choose one in the app.'},
      '"You can choose one in the app.',
    ),
  ];

  test('30 phrases', () async {
    expect(phrases, hasLength(30));
    for (final (text, json, expected) in phrases) {
      if (assistant.waitsForYes) await say('no');
      jarvis
        ..done.clear()
        ..said.clear();
      requests.clear();
      final shown = await say(text, json);
      // One call each: the plain rules don't know any of these.
      expect(requests, hasLength(1), reason: text);
      if (expected.startsWith('"')) {
        expect(shown, startsWith(expected.substring(1)), reason: text);
        expect(jarvis.said.single, shown, reason: text);
        expect(jarvis.done, isEmpty, reason: text);
      } else if (expected == 'playNews') {
        expect(jarvis.done, ['stop', 'playNews'], reason: text);
      } else {
        expect(jarvis.done, [expected], reason: text);
      }
    }
  });

  test('a value that does not fit is never used', () async {
    for (final json in <Map<String, Object?>>[
      {},
      {'action': 'delete_everything'},
      {'action': 5},
      {'action': 'skip_to'},
      {'action': 'skip_to', 'section': 'Sport'},
      {'action': 'skip_section', 'section': 3},
      {'action': 'tell_more', 'story': 'two'},
      {'action': 'tell_more', 'story': 2.5},
      {'action': 'story_question'},
      {'action': 'set_schedule'},
      for (final time in ['8', '8:00', '25:00', '08:60', '08:00:00', 8])
        {'action': 'set_schedule', 'time': time},
      for (final days in [
        <int>[],
        [0],
        [8],
        ['Monday'],
        [1.5],
        'all',
      ])
        {'action': 'set_schedule', 'days': days},
      {
        'action': 'set_schedule',
        'time': '08:00',
        'days': [1, 9],
      },
    ]) {
      expect(await say('hmm hmm', json), AskJarvis.unclear, reason: '$json');
      expect(assistant.waitsForYes, isFalse, reason: '$json');
    }
    expect(jarvis.done, isEmpty);
    expect(
      await say('hmm', {'action': 'tell_more', 'story': 99}),
      contains('There is no story 99'),
    );
  });

  test('a new schedule is saved after a yes, and only then', () async {
    const eight = {'action': 'set_schedule', 'time': '08:00'};
    await say('start at 8 tomorrow', eight);
    expect(assistant.waitsForYes, isTrue);
    expect(jarvis.done, isEmpty);
    requests.clear();
    expect(
      await say('Yes, please!'),
      'Saved. Every day at 8:00 AM, starting tomorrow.',
    );
    expect(jarvis.done, ['save 08:00 [1, 2, 3, 4, 5, 6, 7]']);
    expect(requests, isEmpty); // Understood on the phone.

    // A second yes has nothing left to save.
    jarvis.done.clear();
    await say('yes', {'action': 'answer', 'text': 'Good.'});
    expect(jarvis.done, isEmpty);

    // No, or anything else, drops it.
    for (final text in ['No', 'next', 'why is that']) {
      jarvis.firstCheck = '09:30';
      await say('start at 8 tomorrow', eight);
      await say(text, {'action': 'answer', 'text': 'Because.'});
      await say('yes', {'action': 'answer', 'text': 'Good.'});
    }
    expect(jarvis.done, ['next']);
  });

  test('Gemini can not say yes for you', () async {
    await say('start at 8 tomorrow', {
      'action': 'set_schedule',
      'time': '08:00',
    });
    for (final json in [
      {'action': 'yes'},
      {'action': 'answer', 'text': 'Yes. Saved.'},
      {'action': 'set_schedule', 'time': '08:00', 'confirmed': true},
    ]) {
      await say('hmm', json);
    }
    expect(jarvis.done, isEmpty);
  });

  test('a correction keeps the rest of the proposal', () async {
    await say('only on weekends', {
      'action': 'set_schedule',
      'days': [6, 7],
    });
    expect(
      await say('and make it 11', {'action': 'set_schedule', 'time': '11:00'}),
      startsWith('Saturday and Sunday at 11:00 AM'),
    );
    await say('save it');
    expect(jarvis.done, ['save 11:00 [6, 7]']);
  });

  test('says so when the morning brief is switched off', () async {
    jarvis.morningOn = false;
    await say('start at 8', {'action': 'set_schedule', 'time': '08:00'});
    expect(await say('yes'), contains('the morning brief is switched off'));
    expect(jarvis.done, hasLength(1));
  });

  test('plain commands need no key and no call', () async {
    jarvis.key = null;
    for (final (text, expected) in [
      ('skip the money stuff', 'skipTo Geopolitics'),
      ('say that again', 'repeat'),
      ('next', 'next'),
      ('continue', 'resume'),
      ('skip to tech', 'skipTo Tech'),
      ('stop', 'stop'),
      ('my day', 'playDay'),
    ]) {
      jarvis.done.clear();
      await say(text);
      expect(jarvis.done, [expected], reason: text);
    }
    expect(requests, isEmpty);
    expect(await say('start at 8 tomorrow'), contains('need a Gemini key'));
  });

  test('says when nothing is being read', () async {
    jarvis.playing = false;
    for (final json in [
      {'action': 'skip_to', 'section': 'Tech'},
      {'action': 'skip_section', 'section': 'Tech'},
      {'action': 'next'},
    ]) {
      expect(await say('hmm', json), 'Nothing is being read right now.');
    }
  });

  test('days and dates in words', () {
    expect(daysInWords([1]), 'Every Monday');
    expect(daysInWords([7, 6]), 'Saturday and Sunday');
    expect(daysInWords([1, 2, 3, 4, 5]), 'Monday to Friday');
    expect(daysInWords([2, 3, 4, 5, 6, 7]), 'Every day except Monday');
    // Late in the evening in India, on Thursday 31 December.
    final now = DateTime.utc(2026, 12, 31, 18);
    expect(startDay(DateTime.utc(2026, 12, 31, 18, 20), now), 'today');
    expect(startDay(DateTime.utc(2026, 12, 31, 19), now), 'tomorrow');
    expect(startDay(DateTime.utc(2027, 1, 4, 4), now), 'on Monday');
  });
}
