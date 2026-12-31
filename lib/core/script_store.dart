import 'dart:convert';
import 'dart:io';

import 'jarvis_channel.dart';
import 'skill.dart';

/// A story as it was read, with its number in the brief.
typedef SavedStory = ({int number, String section, String title});

/// Writes the scripts that the Kotlin service reads (BriefScript.kt).
class ScriptStore {
  const ScriptStore({this.jarvis = const JarvisChannel()});

  static const version = 1;

  /// Asked for the folder, so both sides are sure to use the same one.
  final JarvisChannel jarvis;

  /// Saves the news brief.
  Future<void> save(Script script) => _write('script', _toJson(script));

  /// Saves the day briefing in its own file, so the news brief stays ready to
  /// play.
  Future<void> saveDay(Script script) => _write('day', _toJson(script));

  /// The stories of the saved news brief, without anything else that is in it.
  /// Null if there is no brief.
  Future<({String date, List<SavedStory> stories})?> savedStories() async {
    try {
      final file = File('${await jarvis.getFilesDir()}/brief/script.json');
      final json = jsonDecode(await file.readAsString()) as Map;
      final stories = <int, SavedStory>{};
      for (final line in json['utterances'] as List) {
        // Only lines of the news have a number. My day never does.
        if (line case {
          'story': final int number,
          'section': final String section,
          'text': final String text,
        }) {
          stories[number] ??= (number: number, section: section, title: text);
        }
      }
      return (date: json['date'] as String, stories: [...stories.values]);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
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
