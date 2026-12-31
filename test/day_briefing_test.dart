import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/skill.dart';
import 'package:jarvis/skills/day/day_briefing_skill.dart';
import 'package:jarvis/skills/day/weather_client.dart';
import 'package:jarvis/skills/news/digest_client.dart';
import 'package:jarvis/skills/news/news_brief_skill.dart';
import 'package:jarvis/ui/city_section.dart';
import 'package:material_ui/material_ui.dart';

const springfield = City(
  name: 'Springfield',
  latitude: '39.8',
  longitude: '-89.6',
);

class FakeJarvis extends JarvisChannel {
  FakeJarvis({this.city, this.events});

  City? city;

  /// The events, or something to throw, or null for no permission.
  Object? events;

  @override
  Future<City?> getCity() async => city;

  @override
  Future<void> saveCity(City? city) async => this.city = city;

  @override
  Future<List<CalendarEvent>?> getTodaysEvents() async => switch (events) {
    null => null,
    final List<CalendarEvent> list => list,
    final Future<List<CalendarEvent>?> later => later,
    final error => throw error,
  };
}

http.Response forecast([num? rain = 10]) => http.Response(
  jsonEncode({
    'daily': {
      'time': ['2026-12-31'],
      'temperature_2m_max': [32.2],
      'temperature_2m_min': [19.5],
      'precipitation_probability_max': [rain],
    },
  }),
  200,
);

void main() {
  final ctx = SkillContext(now: DateTime.utc(2026, 12, 26, 8));
  const event = CalendarEvent(title: 'Team sync', time: '15:00');

  DayBriefingSkill skill(FakeJarvis jarvis, [MockClientHandler? weather]) =>
      DayBriefingSkill(
        weather: WeatherClient(
          client: MockClient(weather ?? (_) async => forecast()),
        ),
        jarvis: jarvis,
        limit: const Duration(milliseconds: 100),
      );

  Matcher failsWith(String text) => throwsA(
    isA<SkillException>().having((e) => e.message, 'message', contains(text)),
  );

  test('says the weather, then the events', () async {
    Uri? asked;
    final script = await skill(FakeJarvis(city: springfield, events: [event]), (
      r,
    ) {
      asked = r.url;
      return Future.value(forecast());
    }).prepare(ctx);
    expect(script.date, '2026-12-26');
    expect(script.segments.single.section, 'My day');
    expect(script.segments.single.lines, [
      'Today in Springfield, the high is 32 degrees and the low is 20 degrees.',
      'The chance of rain is 10 percent.',
      'You have 1 event left today.',
      'At 3:00 PM, Team sync.',
    ]);
    expect(asked!.host, 'api.open-meteo.com');
    expect(asked!.queryParameters['latitude'], '39.8');
    expect(asked!.queryParameters['timezone'], 'auto');
  });

  test('says how many events there are, but only names five', () {
    List<CalendarEvent> events(int n) => [
      for (var i = 0; i < n; i++) CalendarEvent(title: '$i', time: '1$i:30'),
    ];
    expect(eventLines([]), ['You have nothing left in your calendar today.']);
    expect(eventLines(events(5)), hasLength(6));
    expect(eventLines(events(5)).first, 'You have 5 events left today.');
    expect(eventLines(events(7)), [
      'You have 7 events left today. Here are the first 5.',
      'At 10:30 AM, 0.',
      'At 11:30 AM, 1.',
      'At 12:30 PM, 2.',
      'At 1:30 PM, 3.',
      'At 2:30 PM, 4.',
    ]);
    expect(
      eventLines(const [
        CalendarEvent(title: 'Holiday'),
        CalendarEvent(title: ' Stand\nup ', time: '09:00', started: true),
        CalendarEvent(title: '', time: '10:00'),
      ]).skip(1),
      [
        'All day, Holiday.',
        'Now, Stand up.',
        'At 10:00 AM, an event without a title.',
      ],
    );
  });

  test('cold weather and a missing chance of rain sound right', () {
    expect(weatherLines('Oslo', const Weather(high: 0.6, low: -4.4)), [
      'Today in Oslo, the high is 1 degree and the low is minus 4 degrees.',
    ]);
  });

  test('one part failing leaves only the other', () async {
    for (final broken in <MockClientHandler>[
      (_) async => http.Response('', 500),
      (_) async => http.Response('{}', 200),
      (_) async => throw http.ClientException('No connection'),
      (_) => Completer<http.Response>().future, // Never answers.
    ]) {
      final lines = await skill(
        FakeJarvis(city: springfield, events: [event]),
        broken,
      ).lines();
      expect(lines.first, 'You have 1 event left today.');
    }
    for (final broken in <Object?>[
      null,
      PlatformException(code: 'broken'),
      Completer<List<CalendarEvent>?>().future,
    ]) {
      final lines = await skill(FakeJarvis(city: springfield, events: broken))
          .lines();
      expect(lines, hasLength(2));
      expect(lines.first, startsWith('Today in Springfield'));
    }
  });

  test('My day alone explains why there is nothing to say', () {
    expect(skill(FakeJarvis()).prepare(ctx), failsWith('Choose your city'));
    expect(
      skill(
        FakeJarvis(city: springfield),
        (_) async => http.Response('', 500),
      ).prepare(ctx),
      failsWith("Couldn't get"),
    );
  });

  group('in the news brief', () {
    final digest = File('test/fixtures/latest.json').readAsBytesSync();

    Future<List<String>> sections(DayBriefingSkill day) async {
      final script = await NewsBriefSkill(
        client: DigestClient(
          client: MockClient((_) async => http.Response.bytes(digest, 200)),
        ),
        day: day,
      ).prepare(ctx);
      return script.segments.map((s) => s.section).toList();
    }

    test('the day comes after the news and before the closing', () async {
      final all = await sections(skill(FakeJarvis(city: springfield)));
      expect(all.skip(all.length - 3), ['Entertainment', 'My day', 'Closing']);
    });

    test('the news plays when the day has nothing or never answers', () async {
      final slow = FakeJarvis(
        city: springfield,
        events: Completer<List<CalendarEvent>?>().future,
      );
      for (final day in [
        skill(FakeJarvis()),
        skill(slow, (_) => Completer<http.Response>().future),
      ]) {
        final all = await sections(day);
        expect(all, hasLength(7));
        expect(all, isNot(contains('My day')));
      }
    });
  });

  group('the city search', () {
    Future<void> search(
      WidgetTester tester,
      FakeJarvis jarvis,
      MockClientHandler handler,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CityScreen(
            jarvis: jarvis,
            hasCity: jarvis.city != null,
            weather: WeatherClient(client: MockClient(handler)),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), ' spring ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    testWidgets('saves the city you tap', (tester) async {
      final jarvis = FakeJarvis();
      await search(tester, jarvis, (request) async {
        expect(request.url.queryParameters['name'], 'spring');
        return http.Response(
          jsonEncode({
            'results': [
              {
                'name': 'Springfield',
                'latitude': 39.80172,
                'longitude': -89.64371,
                'admin1': 'Illinois',
                'country': 'United States',
              },
              {'name': 'Springfield', 'latitude': -9.3, 'longitude': 124.3},
            ],
          }),
          200,
        );
      });
      expect(find.text('Leave out the weather'), findsNothing);
      await tester.tap(find.text('Illinois, United States'));
      await tester.pumpAndSettle();
      expect(jarvis.city?.name, 'Springfield');
      expect(jarvis.city?.latitude, '39.80172');
    });

    testWidgets('says when nothing is found or there is no internet', (
      tester,
    ) async {
      final jarvis = FakeJarvis(city: springfield);
      await search(tester, jarvis, (_) async => http.Response('{}', 200));
      expect(find.text('No city with that name'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await search(tester, jarvis, (_) => throw http.ClientException(''));
      expect(find.textContaining("Couldn't search"), findsOneWidget);
      await tester.tap(find.text('Leave out the weather'));
      await tester.pumpAndSettle();
      expect(jarvis.city, isNull);
    });
  });
}
