import '../../core/skill.dart';
import 'digest.dart';
import 'digest_client.dart';
import 'news_script.dart';

/// Reads the top stories of today's news digest.
class NewsBriefSkill implements Skill {
  NewsBriefSkill({DigestClient? client}) : _client = client ?? DigestClient();

  static const skillId = 'news_brief';

  final DigestClient _client;

  @override
  String get id => skillId;

  @override
  String get displayName => 'Morning news brief';

  @override
  Future<Script> prepare(SkillContext ctx) async {
    final body = await _client.fetch();
    final Digest digest;
    try {
      digest = Digest.parse(body);
    } on FormatException {
      throw const SkillException(
        "The news file wasn't in the expected format, so it can't be read.",
      );
    }
    if (digest.date != ctx.todayInIndia) {
      throw const SkillException("Today's news isn't out yet");
    }
    return buildNewsScript(digest);
  }
}
