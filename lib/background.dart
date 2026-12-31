import 'dart:io';

import 'package:flutter/widgets.dart';

import 'core/jarvis_channel.dart';
import 'core/script_store.dart';
import 'core/skill.dart';
import 'skills/day/day_briefing_skill.dart';
import 'skills/news/digest_client.dart';
import 'skills/news/news_brief_skill.dart';

/// Started by Kotlin (BackgroundBrief.kt) while the app is closed. The
/// annotation keeps the release build from removing it.
@pragma('vm:entry-point')
Future<void> buildBriefInBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  await reportBrief(
    // Nobody is there to try again, so this does.
    NewsBriefSkill(client: DigestClient(rounds: 3), day: DayBriefingSkill()),
    const ScriptStore(),
  );
}

/// Saves today's brief, then tells Kotlin that it's ready or what went wrong.
Future<void> reportBrief(
  Skill skill,
  ScriptStore store, [
  JarvisChannel jarvis = const JarvisChannel(),
]) async {
  String? problem;
  try {
    problem = await saveBrief(skill, store);
  } catch (e) {
    // Nobody is there to see a crash, so Kotlin has to hear about it.
    problem = "The news couldn't be prepared ($e).";
  }
  await (problem == null ? jarvis.briefReady() : jarvis.briefFailed(problem));
}

/// Prepares and saves today's brief. Returns null, or why there is none.
Future<String?> saveBrief(Skill skill, ScriptStore store) =>
    prepareAndSave(skill, store.save);

/// The same for any skill, with [save] to choose the file.
Future<String?> prepareAndSave(
  Skill skill,
  Future<void> Function(Script script) save,
) async {
  try {
    await save(await skill.prepare(SkillContext(now: DateTime.now())));
    return null;
  } on SkillException catch (e) {
    return e.message;
  } on FileSystemException {
    return "Couldn't save it. Check the phone's free storage.";
  }
}
