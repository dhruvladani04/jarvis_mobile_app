import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';

class FakeJarvis extends JarvisChannel {
  const FakeJarvis(this.filesDir);

  final String filesDir;

  @override
  Future<String> getFilesDir() async => filesDir;
}

void main() {
  test('lines of a story carry its number', () async {
    final dir = await Directory.systemTemp.createTemp('jarvis_test');
    addTearDown(() => dir.delete(recursive: true));
    await ScriptStore(jarvis: FakeJarvis(dir.path)).save(
      const Script(
        date: '',
        generatedAt: '',
        segments: [
          Segment('Tech', ['Intro', 'Title'], stories: [null, 1]),
        ],
      ),
    );
    final saved = await File('${dir.path}/brief/script.json').readAsString();
    expect((jsonDecode(saved) as Map)['utterances'], [
      {'section': 'Tech', 'text': 'Intro'},
      {'section': 'Tech', 'text': 'Title', 'story': 1},
    ]);
  });

  test('the stories have a file of their own', () async {
    final dir = await Directory.systemTemp.createTemp('jarvis_test');
    addTearDown(() => dir.delete(recursive: true));
    final store = ScriptStore(jarvis: FakeJarvis(dir.path));
    expect(await store.savedStories(), isNull);
    await store.save(
      const Script(
        date: '2026-12-31',
        generatedAt: '',
        segments: [
          Segment('My day', ['Lunch at 1:00 PM']),
        ],
        stories: [
          StoryDetails(
            number: 1,
            section: 'Tech',
            title: 'Title',
            summary: 'Summary.',
            source: 'Paper',
            link: 'https://a.com',
          ),
          StoryDetails(number: 2, section: 'Tech', title: 'Other'),
        ],
      ),
    );
    final file = File('${dir.path}/brief/stories.json');
    expect(await file.readAsString(), isNot(contains('Lunch')));
    final saved = (await store.savedStories())!;
    expect(saved.date, '2026-12-31');
    expect(saved.stories.map((s) => (s.number, s.title, s.link)), [
      (1, 'Title', 'https://a.com'),
      (2, 'Other', null),
    ]);
    await file.writeAsString('{');
    expect(await store.savedStories(), isNull);
  });

  test('the day briefing has its own file', () async {
    final dir = await Directory.systemTemp.createTemp('jarvis_test');
    addTearDown(() => dir.delete(recursive: true));
    await ScriptStore(jarvis: FakeJarvis(dir.path))
        .saveDay(const Script(date: '', generatedAt: '', segments: []));
    final files = await Directory('${dir.path}/brief').list().toList();
    expect(files.single.path, endsWith('day.json'));
  });

  test('saves the file Kotlin reads, replacing the old one', () async {
    final dir = await Directory.systemTemp.createTemp('jarvis_test');
    addTearDown(() => dir.delete(recursive: true));
    final store = ScriptStore(jarvis: FakeJarvis(dir.path));
    Script script(String text) => Script(
      date: '2026-12-26',
      generatedAt: '2026-12-26T11:42:50+05:30',
      segments: [
        Segment('AI & Tech', [text, 'Second']),
      ],
    );

    await store.save(script('Old'));
    await store.save(script('Café – “new”'));

    final files = await Directory('${dir.path}/brief').list().toList();
    expect(files, hasLength(2)); // With stories.json, and no leftovers.
    final saved = await File('${dir.path}/brief/script.json').readAsString();
    expect(jsonDecode(saved), {
      'version': 1,
      'date': '2026-12-26',
      'generated_at': '2026-12-26T11:42:50+05:30',
      'utterances': [
        {'section': 'AI & Tech', 'text': 'Café – “new”'},
        {'section': 'AI & Tech', 'text': 'Second'},
      ],
    });
  });
}
