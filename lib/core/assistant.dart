import 'command_rules.dart';
import 'jarvis_channel.dart';

/// Acts on what you say or type.
class Assistant {
  const Assistant({
    required this.jarvis,
    required this.playNews,
    required this.playDay,
    this.rules = const CommandRules(),
  });

  final JarvisChannel jarvis;
  final CommandRules rules;

  /// Get today's news or the day briefing and read it.
  final Future<void> Function() playNews;
  final Future<void> Function() playDay;

  /// Pauses what is being read, so JARVIS can listen.
  Future<void> pause() => jarvis.control(const Command(CommandKind.pause));

  /// Does what [text] asks. Gives what to show on the screen, if anything.
  Future<String?> act(String text) async {
    await pause();
    final status = await jarvis.getStatus();
    final command = rules.match(
      text,
      sections: status.sections,
      current: status.section,
    );
    if (command == null) {
      return "I don't know that one. Try next, repeat, pause, continue, stop, "
          'skip to finance, play the news or my day.';
    }
    return run(command);
  }

  Future<String?> run(Command command) async {
    switch (command.kind) {
      case CommandKind.playNews:
        await _stop();
        await playNews();
      case CommandKind.myDay:
        await _stop();
        await playDay();
      default:
        if (!await jarvis.control(command)) {
          return 'Nothing is being read right now.';
        }
    }
    return null;
  }

  Future<void> _stop() => jarvis.control(const Command(CommandKind.stop));
}
