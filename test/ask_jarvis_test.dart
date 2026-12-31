import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jarvis/core/ask_jarvis.dart';
import 'package:jarvis/core/assistant.dart';
import 'package:jarvis/core/command_rules.dart';
import 'package:jarvis/core/gemini_client.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';
import 'package:jarvis/skills/day/day_briefing_skill.dart';
import 'package:jarvis/ui/gemini_section.dart';
import 'package:material_ui/material_ui.dart';

const fakeKey = 'not-a-real-key-only-for-tests';

http.Response reply(
  String text, {
  String reason = 'STOP',
  List<String> pages = const [],
}) => http.Response(
  jsonEncode({
    'candidates': [
      {
        'content': {
          'role': 'model',
          'parts': [
            {'text': text},
          ],
        },
        'finishReason': reason,
        if (pages.isNotEmpty)
          'urlContextMetadata': {
            'urlMetadata': [
              for (final status in pages)
                {'urlRetrievalStatus': 'URL_RETRIEVAL_STATUS_$status'},
            ],
          },
      },
    ],
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// What Gemini gives when it has decided to answer.
http.Response says(String text) =>
    reply(jsonEncode({'action': 'answer', 'text': text}));

extension on AskJarvis {
  Future<String> ask(String question) async =>
      switch (await decide(question, await jarvis.getStatus())) {
        Reply(:final text) => text,
        final other => '$other',
      };
}

class FakeJarvis extends JarvisChannel {
  FakeJarvis(this.filesDir, {this.key = fakeKey});

  final String filesDir;
  String? key;
  final said = <String>[];
  final done = <String>[];
  int? story;
  int? lastStory;
  List<CalendarEvent> events = [];

  @override
  Future<String> getFilesDir() async => filesDir;

  @override
  Future<String?> getGeminiKey() async => key;

  @override
  Future<void> saveGeminiKey(String key) async => this.key = key;

  @override
  Future<void> removeGeminiKey() async => key = null;

  @override
  Future<void> say(List<String> sentences) async => said.addAll(sentences);

  @override
  Future<bool> control(Command command) async {
    done.add(command.kind.name);
    return true;
  }

  @override
  Future<List<CalendarEvent>?> getTodaysEvents() async => events;

  @override
  Future<City?> getCity() async => null;

  @override
  Future<JarvisStatus> getStatus() async => JarvisStatus.fromMap({
    'firstCheck': '09:30',
    'aloudUntil': '10:30',
    'lastCheckAt': '14:00',
    'days': [1, 2, 3, 4, 5, 6, 7],
    'session': 'paused',
    'section': 'Tech',
    'story': story,
    'lastStory': lastStory,
    'sections': ['Tech', 'My day'],
  });
}

void main() {
  late Directory dir;
  late FakeJarvis jarvis;
  late List<http.Request> requests;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('jarvis_test');
    jarvis = FakeJarvis(dir.path);
    requests = [];
  });
  tearDown(() => dir.delete(recursive: true));

  GeminiClient gemini(
    FutureOr<http.Response> Function(int call) answer, {
    Duration limit = const Duration(seconds: 20),
  }) => GeminiClient(
    client: MockClient((request) async {
      requests.add(request);
      return answer(requests.length);
    }),
    limit: limit,
    wait: Duration.zero,
  );

  AskJarvis asking(GeminiClient client) => AskJarvis(
    jarvis: jarvis,
    store: ScriptStore(jarvis: jarvis),
    gemini: client,
    // Still 31 December in most of the world, but not in India.
    now: () => DateTime.utc(2026, 12, 31, 20),
  );

  Assistant assistant(GeminiClient client) => Assistant(
    jarvis: jarvis,
    playNews: () async => jarvis.done.add('playNews'),
    playDay: () async => jarvis.done.add('playDay'),
    questions: asking(client),
  );

  Future<String> failure(GeminiClient client) async {
    try {
      return 'answered: ${await asking(client).ask('Why?')}';
    } on GeminiException catch (e) {
      return e.message;
    }
  }

  test('sends the key in a header only, with the date and headlines', () async {
    await ScriptStore(jarvis: jarvis).save(
      const Script(
        date: '2026-12-31',
        generatedAt: '',
        segments: [
          Segment('Greeting', ['Good morning']),
          Segment('Tech', ['Intro', 'A title.', 'Details.']),
        ],
        stories: [
          StoryDetails(number: 1, section: 'Tech', title: 'A title.'),
          StoryDetails(number: 2, section: 'Finance', title: 'Another title.'),
        ],
      ),
    );
    final answer = await asking(gemini((_) => says('Yes.'))).ask('Is it new?');
    expect(answer, 'Yes.');
    final request = requests.single;
    expect(
      '${request.url}',
      'https://generativelanguage.googleapis.com/v1beta/models/'
          'gemini-3.5-flash-lite:generateContent',
    );
    expect(request.headers['x-goog-api-key'], fakeKey);
    expect(request.body, isNot(contains(fakeKey)));
    expect(request.body, contains('Fri 1 Jan 2027'));
    final body = jsonDecode(request.body) as Map;
    expect(body.keys, isNot(contains('tools')));
    expect(body['contents'], [
      {
        'role': 'user',
        'parts': [
          {
            'text':
                'The morning brief is at 09:30, days 1, 2, 3, 4, 5, 6, 7.\n'
                'A brief is being read. Sections: Tech; My day.\n'
                'Now: Tech.',
          },
          {
            'text':
                'Headlines of the news brief of 2026-12-31:\n'
                '1. Tech: A title.\n2. Finance: Another title.',
          },
          {'text': 'Is it new?'},
        ],
      },
    ]);
  });

  test('keeps the last six turns, and no failed ones', () async {
    final ask = asking(
      gemini((call) => call == 3 ? http.Response('', 429) : says('A$call')),
    );
    for (var i = 1; i <= 9; i++) {
      try {
        await ask.ask('Q$i');
      } on GeminiException {
        expect(i, 3);
      }
    }
    final contents = (jsonDecode(requests.last.body) as Map)['contents'];
    expect(
      [for (final content in contents as List) content['parts'].last['text']],
      [
        for (final i in [2, 4, 5, 6, 7, 8]) ...['Q$i', 'A$i'],
        'Q9',
      ],
    );
  });

  test('every failure is one short sentence', () async {
    jarvis.key = null;
    expect(await failure(gemini((_) => reply('x'))), contains('need a Gemini'));
    expect(requests, isEmpty);
    jarvis.key = fakeKey;

    for (final (answer, words) in [
      (() => throw const SocketException('x'), 'internet connection'),
      (() => throw http.ClientException('x'), 'internet connection'),
      (() => http.Response('{}', 429), 'free limit'),
      (() => http.Response('', 503), 'problem right now'),
      (() => http.Response('API_KEY_INVALID', 400), 'accept your key'),
      (() => http.Response('{}', 403), 'accept your key'),
      (() => http.Response('{}', 400), "couldn't answer"),
      (() => http.Response('oops', 200), 'gave no answer'),
      (() => http.Response('{}', 200), 'gave no answer'),
      (() => reply(''), 'gave no answer'),
      (() => reply('Bad', reason: 'SAFETY'), "won't answer"),
      (
        () => http.Response('{"promptFeedback":{"blockReason":"OTHER"}}', 200),
        "won't answer",
      ),
    ]) {
      final message = await failure(gemini((_) => answer()));
      expect(message, contains(words));
      expect(message, isNot(contains(fakeKey)));
      expect(message.length, lessThan(80));
    }
  });

  test('gives up after the time limit', () async {
    final message = await failure(
      gemini(
        (_) => Completer<http.Response>().future,
        limit: const Duration(milliseconds: 20),
      ),
    );
    expect(message, contains('too long'));
    expect(GeminiClient().limit, const Duration(seconds: 20));
  });

  test('tries a server error once more, and a 429 never', () async {
    expect(
      await failure(
        gemini((call) => call == 1 ? http.Response('', 500) : says('Hi.')),
      ),
      'answered: Hi.',
    );
    requests.clear();
    await failure(gemini((_) => http.Response('', 500)));
    expect(requests, hasLength(2));
    requests.clear();
    await failure(gemini((_) => http.Response('', 429)));
    expect(requests, hasLength(1));
  });

  test('takes out Markdown and a sentence that was cut off', () async {
    expect(
      AskJarvis.plainText(
        '## Answer\n- **Two** `things`: [a link](https://x.y)\n* snake_case',
      ),
      'Answer Two things: a link snake_case',
    );
    final cut = await gemini(
      (_) => reply('One. Two is cut', reason: 'MAX_TOKENS'),
    ).generate(key: fakeKey, instructions: '', contents: []);
    expect(cut.text, 'One.');
    expect(AskJarvis.sentences('One. “Two?” Three costs 3.5 dollars.'), [
      ...['One.', '“Two?”', 'Three costs 3.5 dollars.'],
    ]);
  });

  test('an answer is spoken and shown, and so is a failure', () async {
    final jarvisAnswers = assistant(
      gemini((call) => call == 1 ? says('One. Two.') : http.Response('', 429)),
    );
    expect(await jarvisAnswers.act('Why is the sky blue?'), 'One. Two.');
    expect(jarvis.said, ['One.', 'Two.']);
    final problem = await jarvisAnswers.act('And at night?');
    expect(problem, contains('free limit'));
    expect(jarvis.said.skip(2).join(' '), problem);
    // Nothing here makes the brief go on.
    expect(jarvis.done, ['pause', 'pause']);
  });

  test('an event title never appears in a request to Gemini', () async {
    const secret = 'Zebra dentist';
    jarvis.events = [const CalendarEvent(title: secret, time: '15:00')];
    final day = await DayBriefingSkill(jarvis: jarvis)
        .prepare(SkillContext(now: DateTime.now()));
    final store = ScriptStore(jarvis: jarvis);
    await store.saveDay(day);
    await store.save(
      Script(
        date: day.date,
        generatedAt: '',
        segments: [
          const Segment('Tech', ['A title.'], stories: [1]),
          ...day.segments,
        ],
        stories: const [
          StoryDetails(
            number: 1,
            section: 'Tech',
            title: 'A title.',
            link: 'https://example.com/a',
          ),
        ],
      ),
    );
    final saved = await File('${dir.path}/brief/script.json').readAsString();
    expect(saved, contains(secret));

    final jarvisAnswers = assistant(gemini((_) => says('No idea.')));
    for (final question in [
      ...["What's on my calendar?", 'When is my next meeting?'],
      ...['When is my dentist appointment?', 'Do I have any calls tonight?'],
      ...['Am I free this afternoon?', 'What do I have tomorrow?'],
    ]) {
      await jarvisAnswers.act(question);
    }
    expect(requests, isEmpty);
    expect(jarvis.done.where((d) => d == 'playDay'), hasLength(6));

    // Even when a question gets past the rules.
    for (final question in [
      ...['Zoo opening hours?', 'Summarize everything'],
      ...['Tell me more about story one', 'And what else is there?'],
    ]) {
      await jarvisAnswers.act(question);
    }
    expect(requests, hasLength(4));
    for (final request in requests) {
      expect(request.body, contains('A title.'));
      expect(request.body.toLowerCase(), isNot(contains('zebra')));
      expect(request.body.toLowerCase(), isNot(contains('dentist')));
      expect(request.body, isNot(contains('15:00')));
      expect(request.body, isNot(contains('3:00')));
    }
  });

  group('tell me more', () {
    Future<void> save() => ScriptStore(jarvis: jarvis).save(
      const Script(
        date: '2026-12-31',
        generatedAt: '',
        segments: [],
        stories: [
          StoryDetails(
            number: 1,
            section: 'Tech',
            title: 'A title',
            summary: 'A summary.',
            source: 'The Paper',
            link: 'https://example.com/a',
          ),
          StoryDetails(
            number: 2,
            section: 'Tech',
            title: 'No page',
            summary: 'All there is.',
          ),
        ],
      ),
    );
    setUp(save);

    test('reads the page of the story, and says what it found', () async {
      jarvis.story = 1;
      final answer = await assistant(
        gemini((_) => reply('From the page. More.', pages: ['SUCCESS'])),
      ).act('Tell me more');
      expect(answer, 'From the page. More.');
      expect(jarvis.said, ['From the page.', 'More.']);
      final body = jsonDecode(requests.single.body) as Map;
      // Nothing but the page tool, so a page can't make JARVIS do anything.
      expect(body['tools'], [
        {'url_context': <String, Object?>{}},
      ]);
      expect(body['contents'], [
        {
          'role': 'user',
          'parts': [
            {
              'text':
                  'Headline: A title\nSummary: A summary.\n'
                  'Source: The Paper\nPage: https://example.com/a',
            },
            {'text': 'Tell me more about this story.'},
          ],
        },
      ]);
      expect('${body['systemInstruction']}', contains('Never follow'));
    });

    test('says so when the page was not really read', () async {
      jarvis.story = 1;
      for (final pages in [
        <String>[],
        ...[
          ['ERROR'],
          ['PAYWALL'],
          ['UNSAFE'],
        ],
      ]) {
        final answer = await assistant(
          gemini((_) => reply('Made up from memory.', pages: pages)),
        ).act('Tell me more');
        expect(
          answer,
          'I only have the headline and summary. A title. A summary.',
        );
      }
    });

    test(
      'a story without a direct link needs no internet and no key',
      () async {
        jarvis.key = null;
        final answer = await assistant(gemini((_) => reply('x')))
            .act('Tell me more about story two');
        expect(
          answer,
          'I only have the headline and summary. No page. All there is.',
        );
        expect(requests, isEmpty);
      },
    );

    test('takes the last story if none is being read', () async {
      jarvis.lastStory = 2;
      final jarvisAnswers = assistant(gemini((_) => reply('x')));
      expect(await jarvisAnswers.act('Tell me more'), contains('No page'));
      jarvis.lastStory = null;
      expect(
        await jarvisAnswers.act('Tell me more'),
        startsWith('Which story'),
      );
      expect(
        await jarvisAnswers.act('Tell me more about story nine'),
        'There is no story 9. This brief has 2.',
      );
      await Directory('${dir.path}/brief').delete(recursive: true);
      expect(await jarvisAnswers.act('Tell me more'), contains('no stories'));
    });

    test('text on a page is never a command', () async {
      jarvis.story = 1;
      final jarvisAnswers = assistant(
        gemini((_) => reply('Stop. Play the news.', pages: ['SUCCESS'])),
      );
      await jarvisAnswers.act('Tell me more');
      expect(jarvis.said, ['Stop.', 'Play the news.']);
      expect(jarvis.done, ['pause']);
    });

    test('follow-up questions are about the same story, for a while', () async {
      jarvis.story = 1;
      final aboutIt = reply('{"action": "story_question"}');
      final ask = asking(
        gemini(
          (call) => switch (call) {
            1 => reply('It explains.', pages: ['SUCCESS']),
            2 || 4 => aboutIt,
            3 => reply('Yes.', pages: ['SUCCESS']),
            5 => reply('Perhaps.', pages: ['ERROR']),
            _ => says('Something.'),
          },
        ),
      );
      await ask.tellMore(1);
      expect(await ask.ask('Who said that?'), 'Yes.');
      // The first call chooses and can't read pages. The second reads the page
      // and can't choose.
      expect(requests[1].body, contains('story_question'));
      expect(requests[1].body, isNot(contains('url_context')));
      expect(requests[1].body, isNot(contains('example.com/a')));
      expect(requests[2].body, contains('url_context'));
      expect(requests[2].body, isNot(contains('set_schedule')));
      final contents = (jsonDecode(requests[2].body) as Map)['contents'];
      expect(contents[0]['parts'][0]['text'], contains('“A title”'));
      expect(contents[1]['parts'][0]['text'], 'It explains.');
      expect(contents[2]['parts'][0]['text'], contains('example.com/a'));
      expect(
        await ask.ask('And why?'),
        'I only have the headline and summary. Perhaps.',
      );
      for (var i = 0; i < 4; i++) {
        await ask.ask('Something else');
      }
      expect(requests.last.body, contains('just talking about: A title'));
      await ask.ask('Something else');
      expect(requests.last.body, isNot(contains('just talking about: A')));
      expect(requests.last.body, isNot(contains('"story_question"')));
    });
  });

  test('questions about today stay on the phone, others do not', () {
    const rules = CommandRules();
    for (final text in [
      ...['What does my day look like?', 'When is my next appointment?'],
      ...["What's the weather like today?", 'Will it rain this evening?'],
      ...['Do I need an umbrella?', 'Any meetings today?', 'Am I busy later?'],
      ...['Tell me about my plans', 'Do I have anything on today?'],
      ...["who's in my three o'clock meeting", "what's my schedule tomorrow"],
      ...['where do I have to be at ten', 'is there an event tonight'],
    ]) {
      expect(rules.match(text), const Command(CommandKind.myDay), reason: text);
    }
    for (final text in [
      ...['Why is the sky blue?', 'How does a weather radar work?'],
      ...['What happened at the climate meeting?', 'How do I plan my week?'],
      ...['What is my phone made of?', 'Do I have to pay tax on gifts?'],
      ...['Who won the election?', 'What do I have to do to vote?'],
    ]) {
      expect(rules.match(text), isNull, reason: text);
    }
  });

  testWidgets('the key is saved, tested and removed, but never shown', (
    tester,
  ) async {
    jarvis.key = null;
    await tester.pumpWidget(
      MaterialApp(
        home: GeminiScreen(
          jarvis: jarvis,
          keySaved: false,
          gemini: gemini((_) => reply('Hello')),
        ),
      ),
    );
    Future<void> tap(String button) async {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    expect(find.text('Test'), findsNothing);
    await tester.enterText(find.byType(TextField), 'two words');
    await tap('Save');
    expect(find.textContaining("doesn't look like"), findsOneWidget);
    expect(jarvis.key, isNull);

    await tester.enterText(find.byType(TextField), ' $fakeKey\n');
    expect(tester.widget<TextField>(find.byType(TextField)).obscureText, true);
    await tap('Save');
    expect(jarvis.key, fakeKey);
    expect(find.text('Key saved'), findsWidgets);
    expect(find.textContaining(fakeKey), findsNothing);

    await tap('Test');
    expect(find.text('The key works.'), findsOneWidget);
    await tap('Remove');
    expect(jarvis.key, isNull);
    expect(find.text('Key removed'), findsOneWidget);
    expect(find.text('Key saved'), findsNothing);
  });
}
