enum CommandKind {
  next,
  repeat,
  pause,
  resume,
  stop,
  skipTo,
  playNews,
  myDay,
  tellMore,
}

/// Something you can tell JARVIS to do.
class Command {
  const Command(this.kind, {this.section, this.story});

  final CommandKind kind;

  /// Only for [CommandKind.skipTo]: one of the sections being read.
  final String? section;

  /// Only for [CommandKind.tellMore]: a number in the brief, or null for the
  /// story being read.
  final int? story;

  @override
  bool operator ==(Object other) =>
      other is Command &&
      other.kind == kind &&
      other.section == section &&
      other.story == story;

  @override
  int get hashCode => Object.hash(kind, section, story);

  @override
  String toString() => 'Command(${kind.name}, $section, $story)';
}

/// Finds a command in plain words, without internet. It only accepts whole
/// phrases it knows, so "what happens next in Ukraine" isn't "next".
class CommandRules {
  const CommandRules();

  static const _phrases = {
    CommandKind.next: {
      ...{'next', 'next one', 'next story', 'next news', 'skip', 'skip it'},
      ...{'skip this', 'skip that', 'skip story', 'skip this story'},
      ...{'skip this one', 'skip that one', 'skip to next story'},
      ...{'go to next story', 'go to next one', 'move on', 'another one'},
      ...{'play next story', 'read next story', 'skip to next one'},
    },
    CommandKind.repeat: {
      ...{'repeat', 'repeat that', 'repeat it', 'repeat this', 'again'},
      ...{'repeat story', 'repeat this story', 'repeat that story'},
      ...{'say that again', 'say it again', 'read that again', 'once more'},
      ...{'read it again', 'read this story again', 'one more time'},
      ...{'start story again', 'start this story again', 'play that again'},
      ...{'come again', 'pardon', 'what was that', 'what did you say'},
    },
    CommandKind.pause: {
      ...{'pause', 'pause it', 'pause that', 'pause news', 'pause brief'},
      ...{'wait', 'wait a minute', 'wait a moment', 'wait a second'},
      ...{'hold on', 'hang on', 'one moment', 'one second', 'just a second'},
      ...{'just a moment', 'just a minute'},
    },
    CommandKind.resume: {
      ...{'continue', 'continue reading', 'continue news', 'continue brief'},
      ...{'resume', 'resume news', 'resume brief', 'unpause', 'go on'},
      ...{'carry on', 'keep going', 'keep reading', 'go ahead', 'play'},
    },
    CommandKind.stop: {
      ...{'stop', 'stop it', 'stop that', 'stop reading', 'stop talking'},
      ...{'stop news', 'stop brief', 'stop playing', 'be quiet', 'quiet'},
      ...{'silence', 'shut up', 'enough', 'thats enough', 'that is enough'},
      ...{'cancel', 'end', 'end brief', 'im done', 'thats all'},
    },
    CommandKind.playNews: {
      ...{'news', 'news brief', 'brief', 'play news', 'play news brief'},
      ...{'play brief', 'play todays news', 'todays news', 'read news'},
      ...{'read me news', 'read todays news', 'read brief', 'start news'},
      ...{'start brief', 'start news brief', 'morning brief', 'play now'},
      ...{'play morning brief', 'whats news', 'whats in news', 'tell me news'},
      ...{'give me news', 'whats in news today', 'play news again'},
    },
    CommandKind.myDay: {
      ...{'my day', 'play my day', 'read my day', 'tell me about my day'},
      ...{'hows my day', 'how is my day', 'how does my day look'},
      ...{'whats my day like', 'what does my day look like', 'day briefing'},
      ...{'how is my day looking', 'hows my day looking', 'whats on today'},
      ...{'my calendar', 'my schedule', 'my meetings', 'whats on my calendar'},
      ...{'do i have any meetings today', 'what do i have today'},
      ...{'whats on my calendar today', 'whats my schedule today'},
    },
    CommandKind.tellMore: {
      ...{'tell me more', 'more', 'say more', 'more details', 'more info'},
      ...{'tell me more about it', 'tell me more about this'},
      ...{'tell me more about that', 'tell me more about this story'},
      ...{'tell me more about that story', 'tell me more about this one'},
      ...{'tell me more about last story', 'more about this'},
      ...{'more about that', 'more about this story', 'explain', 'explain it'},
      ...{'explain this', 'explain that', 'explain this story'},
      ...{'explain that story', 'give me details', 'give me more details'},
      ...{'i want to know more', 'id like to know more', 'go deeper'},
    },
  };

  /// Other words for a section, for the words its name really has.
  static const _otherWords = {
    'money': 'finance',
    'financial': 'finance',
    'business': 'finance',
    'stock': 'markets',
    'economy': 'finance',
    'technology': 'tech',
    'artificial': 'ai',
    'defence': 'defense',
    'politics': 'geopolitics',
    'world': 'geopolitics',
    'startup': 'startups',
    'movie': 'entertainment',
    'film': 'entertainment',
    'calendar': 'day',
    'weather': 'day',
    'meeting': 'day',
  };

  static final _politeness = RegExp(
    r'\b(?:(?:hey|hi|ok|okay|so|um|uh) )*jarvis\b|'
    r'^(?:hey|ok|okay|um|uh)\b|'
    r'\b(?:please|thanks|thank you)\b|'
    r'^\s*(?:can|could|would|will) you\b|'
    r'\bthe\b|\bfor me\b|\b(?:right )?now$',
  );
  static final _skipTo = RegExp(
    r'^(?:skip|go|jump|move|switch|take me) (?:ahead |straight |over )?to (.+)$|'
    r'^(?:play|read)(?: me)? (.+)$',
  );

  /// Questions that only the phone can answer. Better one too many than one
  /// about your calendar that goes to Gemini.
  static final _aboutMyDay = [
    RegExp(
      '^(?:and |so )?(?!how (?:do|can|should|to) )(?:$_questionWord) .*'
      r'\b(?:my|our) (?:\w+ ){0,3}'
      '(?:$_event|day|calendar|agenda|schedule|plans?|diary|'
      r'morning|afternoon|evening|week|weekend)\b',
    ),
    RegExp(
      '\\b(?:do i have|have i got|i have) (?:an? |any |any other |another )?'
      '(?:$_event|anything|something|plans|time)\\b',
    ),
    RegExp(r'\bdo i have .*\b(?:today|tonight|tomorrow|later|next)\b'),
    RegExp(r'\bwhat (?:else )?(?:do i have|have i got|am i doing)\b(?! to\b)'),
    RegExp(r'\b(?:when|where) (?:do i have|am i|do i need) to be\b'),
    RegExp(r'^am i (?:free|busy|available)\b'),
    RegExp('^(?:any|is there an?|are there any) (?:more |other )?$_event\\b'),
    RegExp('\\b(?:when|what|whats|where|who)\\b.* next $_event\\b'),
    RegExp(
      r'^(?:(?:whats|what is|hows|how is|tell me|play|read|what will|how will) )?'
      r'(?:todays )?weather(?: be| forecast| like| today| tonight| outside|'
      r' this \w+)*$',
    ),
    RegExp(
      r'^(?:will|is) it (?:going to |gonna |be )*'
      r'(?:rain|raining|hot|cold|warm|sunny)(?: today| tonight| outside|'
      r' this \w+)*$',
    ),
    RegExp(
      r'^(?:do|will|should) i (?:need|take|bring) (?:an? |my )?umbrella\b',
    ),
  ];
  static const _questionWord =
      'what|whats|when|whens|where|wheres|who|whos|how|hows|do|does|did|am|is|'
      'are|have|tell|show|read|play|any|which|will|give|check|list';
  static const _event =
      '(?:meetings?|appointments?|events?|calls?|interviews?|reminders?)';

  static final _moreAbout = RegExp(
    r'^(?:(?:tell me |say |know |give me )?(?:more|details|more details) '
    r'(?:about|on) |explain )(?:(story|number|story number) )?(\w+)'
    r'( story| one)?$',
  );
  static const _numbers = [
    ...['one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine'],
    ...['ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen'],
  ];
  static const _ordinals = [
    ...['first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh'],
    ...['eighth', 'ninth', 'tenth', 'eleventh', 'twelfth', 'thirteenth'],
    ...['fourteenth', 'fifteenth'],
  ];

  /// What the phone may hear for "story two" and "story four".
  static const _soundsLike = {'to': 2, 'too': 2, 'for': 4};

  static final _skipOver = RegExp(r'^skip (.+)$');
  static const _thisSection = {
    ...{'next section', 'skip section', 'skip this section'},
    ...{'skip to next section', 'go to next section', 'next topic'},
  };

  /// The command in [text], or null if there is none. [sections] are the ones
  /// being read, in order, and [current] is where JARVIS is.
  Command? match(
    String text, {
    List<String> sections = const [],
    String? current,
  }) {
    final said = _simplify(text);
    if (said == 'now' || said.isEmpty) return null;
    for (final MapEntry(key: kind, value: phrases) in _phrases.entries) {
      if (phrases.contains(said)) return Command(kind);
    }
    if (_thisSection.contains(said)) return _after(current, sections);
    if (_skipTo.firstMatch(said) case final match?) {
      final section = findSection(match[1] ?? match[2]!, sections);
      if (section != null) return Command(CommandKind.skipTo, section: section);
    }
    if (_moreAbout.firstMatch(said) case final match?) {
      final story = _storyNumber(match);
      if (story != null) return Command(CommandKind.tellMore, story: story);
    }
    // Only the section being read can be skipped.
    if (_skipOver.firstMatch(said) case final match?) {
      final section = findSection(match[1]!, sections);
      if (section != null && section == current) {
        return _after(current, sections);
      }
    }
    return _aboutMyDay.any((question) => question.hasMatch(said))
        ? const Command(CommandKind.myDay)
        : null;
  }

  static int? _storyNumber(RegExpMatch match) {
    final [before, word, after] = match.groups([1, 2, 3]);
    if (before == null && after == null) return null;
    final ordinal = _ordinals.indexOf(word!) + 1;
    if (ordinal > 0) return ordinal;
    if (before == null) return null;
    final number = _numbers.indexOf(word) + 1;
    return number > 0 ? number : _soundsLike[word] ?? int.tryParse(word);
  }

  static const _yes = {
    ...{'yes', 'yes please', 'yeah', 'yep', 'yup', 'sure', 'ok', 'okay'},
    ...{
      'yes save it',
      'save it',
      'save',
      'please save it',
      'do it',
      'go ahead',
    },
    ...{'yes do it', 'yes go ahead', 'yes you should', 'correct', 'right'},
    ...{'thats right', 'yes thats right', 'of course', 'please do'},
  };
  static const _no = {
    ...{'no', 'no thanks', 'no thank you', 'nope', 'nah', 'cancel', 'dont'},
    ...{'dont save it', 'no dont', 'no dont save it', 'never mind'},
    ...{'nevermind', 'forget it', 'not now', 'leave it', 'no leave it'},
  };

  /// The answer to a question with only two answers, or null for anything else.
  static bool? yesOrNo(String text) {
    final said = _plain(text).replaceAll(RegExp(r'^jarvis | jarvis$'), '');
    return _yes.contains(said) ? true : (_no.contains(said) ? false : null);
  }

  /// Where skipping [section] leads to. Null if it isn't the one being read, or
  /// if nothing comes after it.
  static Command? skipOver(
    String section, {
    required List<String> sections,
    required String? current,
  }) => section == current ? _after(current, sections) : null;

  /// The section that [words] are about, or null if none or several are.
  static String? findSection(String words, List<String> sections) {
    final said = _words(words);
    if (said.isEmpty) return null;
    final found = [
      for (final section in sections)
        // Every word has to fit, so "play the finance minister" doesn't.
        if (said.every(_words(section).contains)) section,
    ];
    return found.length == 1 ? found.single : null;
  }

  static Command? _after(String? current, List<String> sections) {
    final next = sections.indexOf(current ?? '') + 1;
    return next == 0 || next >= sections.length
        ? null
        : Command(CommandKind.skipTo, section: sections[next]);
  }

  /// Lower case, without punctuation.
  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll(RegExp("['’]"), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  /// Also without politeness and extra spaces.
  static String _simplify(String text) =>
      _plain(text)
          .replaceAll(_politeness, ' ')
          .replaceAll(RegExp(' +'), ' ')
          .trim();

  static Set<String> _words(String text) => {
    for (final word in _simplify(text).split(' '))
      if (!const {
        ...{'', 'and', 'news', 'section', 'story', 'stories', 'part', 'bit'},
        ...{'stuff', 'my'},
      }.contains(word))
        _otherWords[word] ?? _otherWords[_singular(word)] ?? word,
  };

  static String _singular(String word) =>
      word.endsWith('s') ? word.substring(0, word.length - 1) : word;
}
