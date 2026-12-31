import 'package:material_ui/material_ui.dart';

import 'core/script_store.dart';
import 'core/skill_registry.dart';
import 'skills/day/day_briefing_skill.dart';
import 'skills/news/news_brief_skill.dart';
import 'ui/home_screen.dart';

void main() {
  final day = DayBriefingSkill();
  runApp(JarvisApp(skills: SkillRegistry([NewsBriefSkill(day: day), day])));
}

class JarvisApp extends StatelessWidget {
  const JarvisApp({
    super.key,
    required this.skills,
    this.store = const ScriptStore(),
  });

  final SkillRegistry skills;
  final ScriptStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'JARVIS',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
    ),
    home: HomeScreen(skills: skills, store: store),
  );
}
