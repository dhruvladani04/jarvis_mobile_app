import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jarvis/core/skill.dart';
import 'package:jarvis/skills/news/digest.dart';
import 'package:jarvis/skills/news/digest_client.dart';
import 'package:jarvis/skills/news/news_brief_skill.dart';
import 'package:jarvis/skills/news/news_script.dart';

void main() {
  final bytes = File('test/fixtures/latest.json').readAsBytesSync();
  final digest = Digest.parse(utf8.decode(bytes));
  final fixtureDay = SkillContext(now: DateTime.utc(2026, 12, 26, 8));

  http.Response ok() => http.Response.bytes(bytes, 200);

  Future<Script> prepare(
    MockClientHandler handler, {
    SkillContext? ctx,
    Duration timeout = const Duration(seconds: 5),
  }) => NewsBriefSkill(
    client: DigestClient(client: MockClient(handler), timeout: timeout),
  ).prepare(ctx ?? fixtureDay);

  Matcher failsWith(String text) => throwsA(
    isA<SkillException>().having((e) => e.message, 'message', contains(text)),
  );

  test('the file parses into five sections in order', () {
    expect(digest.sectors.map((s) => s.name), [
      'AI & Tech',
      'Finance & Markets',
      'Geopolitics & Defense',
      'Startups, Science & Energy',
      'Entertainment',
    ]);
  });

  test('a file with the wrong shape is a format error', () {
    for (final body in ['', '[]', '{"date": "2026-12-26"}', '<html>']) {
      expect(() => Digest.parse(body), throwsFormatException, reason: body);
    }
  });

  test('the script has greeting, 3 stories a section and closing', () {
    final segments = buildNewsScript(digest).segments;
    expect(segments.first.lines, ["Dhruv, today's news brief is ready."]);
    expect(segments.last.lines, ["That's your brief. Have a good day."]);
    final sections = segments.sublist(1, segments.length - 1);
    expect(sections, hasLength(5));
    expect(sections.first.lines.first, 'AI & Tech. 26 stories.');
    for (final (i, section) in sections.indexed) {
      final titles = digest.sectors[i].top.map(cleanTitle).toList();
      expect(section.lines.where(titles.contains), titles.take(3));
    }
    final spoken = segments.expand((s) => s.lines).join('\n');
    expect(
      spoken,
      isNot(matches(RegExp(r'https?:|www\.|…|\.\.\.|Hacker News'))),
    );
    // About 150 words a minute, so 3 to 4 minutes.
    expect(spoken.split(RegExp(r'\s+')).length, inInclusiveRange(400, 650));
  });

  test('summaries become one clean sentence, or nothing', () {
    const cases = {
      '': null,
      'It was cut off before the […]': null,
      'It was cut off before the,…': null,
      'It was cut off before the ...': null,
      'Read https://example.com/a for more.': null,
      '298 points · 180 comments on Hacker News': null,
      'This is whole. This one is cut […]': 'This is whole.',
      'See example.com/news today. This is clean.': 'This is clean.',
      'Mr. Smith left the U.S. Navy. He is 40.':
          'Mr. Smith left the U.S. Navy.',
      "A film as 'Mr. Irrelevant' opens. Next.":
          "A film as 'Mr. Irrelevant' opens.",
      'He said it was “not so far': null,
      'Today’s Archive Submissions Search Calendar RSS Education About Discuss '
              'Picture of the Day Discover the cosmos! Each day has an image.':
          'Each day has an image.',
      'He said “no.” Then he left.': 'He said “no.”',
      'Up 5.5 percent, with no full stop': 'Up 5.5 percent, with no full stop',
      'stern and deck \u2060with images': 'stern and deck with images',
    };
    cases.forEach((summary, expected) {
      expect(cleanSummary(summary), expected, reason: summary);
    });
  });

  test('titles lose addresses, cut-off endings and outlet names', () {
    String clean(String title) =>
        cleanTitle(Story(title: title, source: 'Reuters'));
    expect(clean('Ask HN: Is it on?'), 'Is it on?');
    expect(clean('Oil rises - Reuters'), 'Oil rises');
    expect(clean('Oil rises again…'), 'Oil rises again');
    expect(clean('Look https://a.com/b now'), 'Look now');
  });

  test('only one story about a topic is read, and the next one moves up', () {
    Story story(String title, [String topic = '']) =>
        Story(title: title, topic: topic);
    List<String> titles(List<Story> top) =>
        pickStories(Sector(name: '', count: 0, top: top))
            .map((s) => s.title)
            .toList();

    expect(
      titles([
        ...[story('a', 'fed'), story('b', 'fed'), story('c'), story('d')],
        ...[story('e', 'oil'), story('f', 'oil'), story('g')],
      ]),
      ['a', 'c', 'd'],
    );
    // The section runs out.
    expect(titles([story('a', 'fed'), story('b', 'fed'), story('c')]), [
      'a',
      'c',
    ]);
  });

  test('wire codes at the start are removed, and nothing else', () {
    const cases = {
      'GLOBAL-MARKETS/ (UPDATE 5, PIX):GLOBAL MARKETS-World shares stay down':
          'World shares stay down',
      'USA-FED/MINUTES (WRAPUP 2):WRAPUP 2-Fed holds': 'Fed holds',
      'UPDATE 1-Oil rises': 'Oil rises',
      'US-China talks begin': 'US-China talks begin',
      'NATO-Ukraine council meets': 'NATO-Ukraine council meets',
      'AI/ML: what it means': 'AI/ML: what it means',
      'TB 26-11: Woven fabric': 'TB 26-11: Woven fabric',
    };
    cases.forEach((text, expected) {
      expect(cleanTitle(Story(title: text)), expected, reason: text);
      expect(cleanSummary(text), expected, reason: text);
    });
  });

  test('sentences with contact details are skipped', () {
    for (final contact in [
      'For more information, contact Kamili J. Shaw, Langley.',
      'For further information contact the press office.',
      'Write to press.office@example.co.uk today.',
      'Call +91 22 4000 1234 for tickets.',
      'Call (202) 555-0143 now.',
      'Call 202-555-0143 now.',
    ]) {
      expect(cleanSummary('$contact This is news.'), 'This is news.');
      expect(cleanSummary(contact), isNull);
    }
    for (final fine in [
      'It cost \$1,200 in 2026-2027.',
      'About 15,000 claims were settled for 425 million on 30 December 2026.',
      'The score was 110-98 after 48 minutes.',
    ]) {
      expect(cleanSummary(fine), fine);
    }
  });

  test('a summary that nearly repeats the title is left out', () {
    List<String> lines(String title, String summary) => buildNewsScript(
      Digest(
        date: '',
        generatedAt: '',
        sectors: [
          Sector(
            name: 'A',
            count: 1,
            top: [Story(title: title, summary: summary)],
          ),
        ],
      ),
    ).segments[1].lines.sublist(1);

    const shares = 'World shares stay down after hawkish Fed minutes';
    expect(lines(shares, 'World shares stay down after Fed minutes.'), [
      shares,
    ]);
    const settles =
        'Reckitt to pay \$425 million to settle baby formula claims';
    const detail =
        'The claims say its Mead Johnson formula caused a severe bowel illness.';
    expect(lines(settles, detail), [settles, detail]);
  });

  test('the first link that is not a redirect is the page of a story', () {
    String? link(List<String> links) =>
        Story(title: '', links: links).directLink;
    const google = 'https://news.google.com/rss/articles/CBMi?oc=5';
    expect(
      link([google, 'https://a.com/1', 'https://b.com']),
      'https://a.com/1',
    );
    expect(link(['http://a.com', google]), 'http://a.com');
    expect(link([google, google]), isNull);
    expect(link(['', 'ftp://a.com', 'http://localhost/x', 'nonsense']), isNull);
  });

  test('keeps what questions about the stories need', () {
    final script = buildNewsScript(
      Digest.parse(
        File('test/fixtures/digest-2026-12-31.json').readAsStringSync(),
      ),
      dayLines: ['Lunch at 1:00 PM'],
    );
    final numbers = {
      for (final segment in script.segments) ...segment.stories.nonNulls,
    };
    expect(script.stories.map((s) => s.number), numbers);
    expect(numbers.last, 15);
    // The same titles that are read, under the same numbers.
    for (final segment in script.segments) {
      for (final (i, number) in segment.stories.indexed) {
        if (number == null || segment.stories[i - 1] == number) continue;
        final story = script.stories[number - 1];
        expect(story.title, segment.lines[i]);
        expect(story.section, segment.section);
      }
    }
    final links = script.stories.map((s) => s.link).nonNulls;
    expect(links.length, greaterThan(9));
    expect(links.where((l) => l.contains('news.google.com')), isEmpty);
    expect(script.stories.map((s) => s.summary).join(), isNot(contains('…')));
    expect(script.stories.map((s) => s.title).join(), isNot(contains('Lunch')));
  });

  test('the 31 December digest is read without its problems', () {
    final digest = Digest.parse(
      File('test/fixtures/digest-2026-12-31.json').readAsStringSync(),
    );
    final segments = buildNewsScript(digest).segments;
    final finance = segments.singleWhere(
      (s) => s.section == 'Finance & Markets',
    );
    // The first seven stories are all about the Fed.
    expect(finance.lines, [
      'Finance & Markets. 185 stories.',
      startsWith('Fed December meeting minutes show strong lean'),
      startsWith('The Federal Reserve was so worried'),
      startsWith('Kering CEO de Meo apologises'),
      startsWith('Luca de Meo says'),
      startsWith('After weeks of speculation, NSA identifies'),
    ]);
    // Read on its own, because it's behind the first Fed story in the brief.
    final shares = digest.sectors[1].top[1];
    expect(
      cleanSummary(shares.summary),
      'World shares stay down after Fed minutes, '
      'oil drops as US inventories rise',
    );
    final spoken = segments.expand((s) => s.lines).join('\n');
    expect(spoken, isNot(matches(RegExp('@|contact|MARKETS|PDF'))));
    expect(spoken, contains('Flammability test results are reported'));
  });

  test('stories are numbered through the whole brief', () {
    final segments = buildNewsScript(digest).segments;
    expect(segments.first.stories, isEmpty);
    expect(segments[1].stories.toSet(), {null, 1, 2, 3});
    expect(segments[2].stories.toSet(), {null, 4, 5, 6});
    for (final segment in segments.sublist(1, 6)) {
      expect(segment.stories, hasLength(segment.lines.length));
      expect(segment.stories.first, isNull); // "AI & Tech. 26 stories."
    }
  });

  test('a story without a clean summary is read by title only', () {
    final script = buildNewsScript(
      const Digest(
        date: '',
        generatedAt: '',
        sectors: [
          Sector(
            name: 'Short',
            count: 1,
            top: [Story(title: 'Only a title')],
          ),
          Sector(name: 'Empty', count: 0, top: []),
        ],
      ),
    );
    expect(script.segments[1].lines, ['Short. 1 story.', 'Only a title']);
    expect(script.segments[2].lines, ['Empty. No stories.']);
  });

  test("another day's file is not out yet", () {
    final nextDay = SkillContext(now: DateTime.utc(2026, 12, 27, 3));
    expect(
      prepare((_) async => ok(), ctx: nextDay),
      failsWith("Today's news isn't out yet"),
    );
  });

  test('the day changes at midnight in India', () {
    String day(int hour, int minute) =>
        SkillContext(now: DateTime.utc(2026, 12, 26, hour, minute))
            .todayInIndia;
    expect(day(18, 29), '2026-12-26');
    expect(day(18, 30), '2026-12-27');
  });

  test('the backup is used once when the main address fails', () async {
    for (final failure in <MockClientHandler>[
      (_) async => http.Response('', 500),
      (_) async => throw http.ClientException('No connection'),
      (_) => Completer<http.Response>().future, // Never answers.
    ]) {
      final urls = <Uri>[];
      final script = await prepare((request) {
        urls.add(request.url);
        return request.url == DigestClient.mainUrl
            ? failure(request)
            : Future.value(ok());
      }, timeout: const Duration(milliseconds: 50));
      expect(script.date, '2026-12-26');
      expect(urls, [DigestClient.mainUrl, DigestClient.backupUrl]);
    }
  });

  test('both addresses failing gives a clear error', () {
    expect(
      prepare((_) async => http.Response('', 404)),
      failsWith("Couldn't get the news"),
    );
  });

  test('a background download tries both addresses again', () async {
    final urls = <Uri>[];
    final client = DigestClient(
      client: MockClient((request) async {
        urls.add(request.url);
        if (urls.length <= 2) throw http.ClientException('No connection');
        return ok();
      }),
      rounds: 3,
      wait: Duration.zero,
    );
    expect(await client.fetch(), utf8.decode(bytes));
    expect(urls, [
      DigestClient.mainUrl,
      DigestClient.backupUrl,
      DigestClient.mainUrl,
    ]);
  });

  test('a background download gives up after 3 rounds', () async {
    var tries = 0;
    final client = DigestClient(
      client: MockClient((_) async {
        tries++;
        return http.Response('', 500);
      }),
      rounds: 3,
      wait: Duration.zero,
    );
    await expectLater(client.fetch(), failsWith("Couldn't get the news"));
    expect(tries, 6);
  });

  test('downloads that never answer stop at the time limit', () async {
    final clock = Stopwatch()..start();
    var tries = 0;
    final client = DigestClient(
      client: MockClient((_) {
        tries++;
        return Completer<http.Response>().future;
      }),
      timeout: const Duration(milliseconds: 200),
      rounds: 3,
      wait: const Duration(milliseconds: 100),
      limit: const Duration(milliseconds: 600),
    );
    await expectLater(client.fetch(), failsWith("Couldn't get the news"));
    expect(tries, 3); // Two full ones, then what was left of the time.
    expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('an unreadable file gives a clear error', () {
    expect(
      prepare((_) async => http.Response('<html>', 200)),
      failsWith('expected format'),
    );
  });
}
