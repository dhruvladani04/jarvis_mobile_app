import 'skill.dart';

/// Holds every skill, by id.
class SkillRegistry {
  SkillRegistry(Iterable<Skill> skills)
    : _skills = {for (final skill in skills) skill.id: skill};

  final Map<String, Skill> _skills;

  Skill operator [](String id) =>
      _skills[id] ?? (throw ArgumentError.value(id, 'id', 'No such skill'));
}
