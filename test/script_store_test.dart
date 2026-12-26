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
    expect(files, hasLength(1));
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
