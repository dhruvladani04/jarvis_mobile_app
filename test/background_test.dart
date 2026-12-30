import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/background.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';

const script = Script(date: '2026-12-28', generatedAt: '', segments: []);

class FakeSkill implements Skill {
  FakeSkill([this.error]);

  final Object? error;

  @override
  String get id => 'fake';

  @override
  String get displayName => 'Fake';

  @override
  Future<Script> prepare(SkillContext ctx) async =>
      error == null ? script : throw error!;
}

class FakeJarvis extends JarvisChannel {
  final reports = <String>[];

  @override
  Future<void> briefReady() async => reports.add('ready');

  @override
  Future<void> briefFailed(String problem) async => reports.add(problem);
}

class FakeStore extends ScriptStore {
  FakeStore([this.error]);

  final Object? error;
  final saved = <Script>[];

  @override
  Future<void> save(Script script) async =>
      error == null ? saved.add(script) : throw error!;
}

void main() {
  Future<String> report({Object? skillError, Object? storeError}) async {
    final jarvis = FakeJarvis();
    final store = FakeStore(storeError);
    await reportBrief(FakeSkill(skillError), store, jarvis);
    expect(store.saved, [if (jarvis.reports.single == 'ready') script]);
    return jarvis.reports.single;
  }

  test('Kotlin hears that the brief is ready, after it is saved', () async {
    expect(await report(), 'ready');
  });

  test('Kotlin hears every kind of problem', () async {
    expect(
      await report(skillError: const SkillException('Not out')),
      'Not out',
    );
    expect(
      await report(storeError: const FileSystemException('Full')),
      contains('free storage'),
    );
    expect(
      await report(skillError: StateError('Bug')),
      contains("couldn't be prepared"),
    );
  });
}
