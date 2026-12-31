import 'dart:convert';
import 'dart:io';

import 'jarvis_channel.dart';
import 'skill.dart';

/// Writes the scripts that the Kotlin service reads (BriefScript.kt).
class ScriptStore {
  const ScriptStore({this.jarvis = const JarvisChannel()});

  static const version = 1;

  /// Asked for the folder, so both sides are sure to use the same one.
  final JarvisChannel jarvis;

  /// Saves the news brief, and in a second file what questions about its stories
  /// need.
  Future<void> save(Script script) async {
    await _write('stories', {
      'version': version,
      'date': script.date,
      'stories': [
        for (final story in script.stories)
          {
            'number': story.number,
            'section': story.section,
            'title': story.title,
            'summary': story.summary,
            'source': story.source,
            'link': ?story.link,
          },
      ],
    });
    await _write('script', _toJson(script));
  }

  /// Saves the day briefing in its own file, so the news brief stays ready to
  /// play.
  Future<void> saveDay(Script script) => _write('day', _toJson(script));

  /// The stories of the saved news brief, and its date. There is nothing from
  /// the calendar in this file. Null if there is no brief yet.
  Future<({String date, List<StoryDetails> stories})?> savedStories() async {
    try {
      final file = File('${await jarvis.getFilesDir()}/brief/stories.json');
      final json = jsonDecode(await file.readAsString());
      if (json case {
        'version': version,
        'date': final String date,
        'stories': final List stories,
      }) {
        return (
          date: date,
          stories: [
            for (final story in stories)
              if (story case {
                'number': final int number,
                'section': final String section,
                'title': final String title,
                'summary': final String summary,
                'source': final String source,
              })
                StoryDetails(
                  number: number,
                  section: section,
                  title: title,
                  summary: summary,
                  source: source,
                  link: story['link'] as String?,
                ),
          ],
        );
      }
    } on FileSystemException {
      // Nothing is saved yet.
    } on FormatException {
      // Not something this version wrote.
    }
    return null;
  }

  Future<void> _write(String name, Map<String, Object> json) async {
    final folder = Directory('${await jarvis.getFilesDir()}/brief');
    await folder.create(recursive: true);
    // Written under another name first, so Kotlin never reads half a file. The
    // name is unique, because the screen and the background can both be saving.
    final now = DateTime.now().microsecondsSinceEpoch;
    final temp = File('${folder.path}/$name.$now.tmp');
    await temp.writeAsString(jsonEncode(json), flush: true);
    await temp.rename('${folder.path}/$name.json');
  }

  static Map<String, Object> _toJson(Script script) => {
    'version': version,
    'date': script.date,
    'generated_at': script.generatedAt,
    'utterances': [
      for (final segment in script.segments)
        for (final (i, line) in segment.lines.indexed)
          {
            'section': segment.section,
            'text': line,
            'story': ?segment.stories.elementAtOrNull(i),
          },
    ],
  };
}
