import 'dart:convert';
import 'dart:io';

import 'jarvis_channel.dart';
import 'skill.dart';

/// Writes the script that the Kotlin service reads (BriefScript.kt).
class ScriptStore {
  const ScriptStore({this.jarvis = const JarvisChannel()});

  static const version = 1;

  /// Asked for the folder, so both sides are sure to use the same one.
  final JarvisChannel jarvis;

  Future<void> save(Script script) async {
    final folder = Directory('${await jarvis.getFilesDir()}/brief');
    await folder.create(recursive: true);
    // Written under another name first, so Kotlin never reads half a file. The
    // name is unique, because the screen and the background can both be saving.
    final now = DateTime.now().microsecondsSinceEpoch;
    final temp = File('${folder.path}/script.$now.tmp');
    await temp.writeAsString(jsonEncode(_toJson(script)), flush: true);
    await temp.rename('${folder.path}/script.json');
  }

  static Map<String, Object> _toJson(Script script) => {
    'version': version,
    'date': script.date,
    'generated_at': script.generatedAt,
    'utterances': [
      for (final segment in script.segments)
        for (final line in segment.lines)
          {'section': segment.section, 'text': line},
    ],
  };
}
