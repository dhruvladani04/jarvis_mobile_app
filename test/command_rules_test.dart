import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/command_rules.dart';

const sections = [
  ...['Greeting', 'AI & Tech', 'Finance & Markets', 'Geopolitics & Defense'],
  ...['Startups, Science & Energy', 'Entertainment', 'My day', 'Closing'],
];

void main() {
  Command? match(String text, {String? current = 'AI & Tech'}) =>
      const CommandRules().match(text, sections: sections, current: current);

  test('knows the common ways to say each command', () {
    const cases = {
      CommandKind.next: [
        'Next',
        'next story please',
        'Skip this one.',
        'Move on',
      ],
      CommandKind.repeat: ['Repeat', 'Say that again!', 'What was that?'],
      CommandKind.pause: ['pause', 'Hang on', 'Jarvis, wait a minute'],
      CommandKind.resume: ['Continue', 'go on', 'Please resume the news'],
      CommandKind.stop: ['stop', "That's enough", 'Hey Jarvis, be quiet'],
      CommandKind.playNews: [
        'Play the news',
        "What's the news?",
        'morning brief',
      ],
      CommandKind.myDay: [
        ...['My day', "What's on my calendar today?", "How's my day looking"],
        'Can you play my day for me',
      ],
    };
    cases.forEach((kind, texts) {
      for (final text in texts) {
        expect(match(text), Command(kind), reason: text);
      }
    });
  });

  test('no phrase belongs to two commands or can never be reached', () {
    // Everything is compared after the same clean-up as what you say.
    for (final text in ['the news', 'news', 'play', 'again', 'end']) {
      expect(match(text), isNotNull, reason: text);
    }
  });

  test('skips to a section by any of its words', () {
    const cases = {
      'Skip to finance': 'Finance & Markets',
      'go to the markets section': 'Finance & Markets',
      'jump to money': 'Finance & Markets',
      'skip to AI and tech': 'AI & Tech',
      'skip to technology': 'AI & Tech',
      'skip to science': 'Startups, Science & Energy',
      'go to politics': 'Geopolitics & Defense',
      'skip to defence': 'Geopolitics & Defense',
      'play the entertainment news': 'Entertainment',
      'read me the movies': 'Entertainment',
      'skip to the weather': 'My day',
      'skip to my day': 'My day',
    };
    cases.forEach((text, section) {
      expect(
        match(text),
        Command(CommandKind.skipTo, section: section),
        reason: text,
      );
    });
    expect(match('skip to sport'), isNull);
    expect(match('skip to'), isNull);
    // Nothing is being read, so there is nowhere to go.
    expect(const CommandRules().match('skip to finance'), isNull);
  });

  test('tell me more finds the number of the story', () {
    const cases = {
      'Tell me more': null,
      'tell me more about this story, please': null,
      'Explain that': null,
      'Tell me more about story two': 2,
      'tell me more about story to': 2,
      'more about story 12': 12,
      'tell me more about number four': 4,
      'tell me more about the second story': 2,
      'more details on the third one': 3,
      'explain story one': 1,
    };
    cases.forEach((text, story) {
      expect(
        match(text),
        Command(CommandKind.tellMore, story: story),
        reason: text,
      );
    });
    for (final text in [
      ...['tell me more about finance', 'tell me more about two'],
      ...['explain inflation', 'more about story telling'],
    ]) {
      expect(match(text), isNull, reason: text);
    }
  });

  test('skips the section being read, but no other', () {
    const next = Command(CommandKind.skipTo, section: 'Finance & Markets');
    for (final text in ['next section', 'skip this section', 'skip the tech']) {
      expect(match(text), next, reason: text);
    }
    expect(match('skip finance'), isNull);
    expect(match('next section', current: 'Closing'), isNull);
    expect(match('next section', current: null), isNull);
  });

  test('questions are not commands', () {
    for (final text in [
      ...['', '?', 'What happens next in Ukraine?', 'Who is Tom Lee?'],
      ...['Why did oil stop rising', 'Play the finance minister quote'],
      ...['Will the ceasefire continue', 'now'],
      ...[
        'Is there any news about the strikes on Cuba?',
        'start at 8 tomorrow',
      ],
    ]) {
      expect(match(text), isNull, reason: text);
    }
  });
}
