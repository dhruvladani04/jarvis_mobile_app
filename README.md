# JARVIS

A personal Android assistant that reads the news aloud every morning, at 9:30 unless you choose another time, even when the phone is locked and the app is closed.

Flutter builds the screens and the text. A small Kotlin layer handles everything that has to work while Flutter isn't running: alarms, speech and restarts. There is no backend and no account. Speech is generated on the phone. Questions are optional: they go to Google's Gemini, with a key of your own.

![Platform](https://img.shields.io/badge/platform-Android%208.0%2B-3DDC84)
![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B)
![Kotlin](https://img.shields.io/badge/Kotlin-2.4-7F52FF)

- [What it does](#what-it-does)
- [How it works](#how-it-works)
- [Getting started](#getting-started)
- [Project structure](#project-structure)
- [Design decisions](#design-decisions)
- [When things go wrong](#when-things-go-wrong)
- [Testing](#testing)
- [Changing it](#changing-it)
- [Status and roadmap](#status-and-roadmap)

## What it does

- **Morning brief.** Plays a chime, then reads the top three stories from each section of the day's [news digest](https://github.com/dhruvladani04/news-digest). It takes about 3 to 5 minutes. Only one story about each topic is read, so one big event can't fill a section.
- **Your day.** After the news come today's weather for the city you choose, and what is left in the phone's calendar. **My day** plays that part alone. Both are optional.
- **Voice controls.** Tap the microphone or type: next, repeat, pause, continue, stop, skip to a section, play the news or my day. JARVIS pauses, listens once and does it. These work without internet, apart from the phone's own speech recognition, which may need it.
- **Questions.** Anything that isn't a command goes to Gemini, and JARVIS says and shows the answer in one to three sentences. A brief stays paused until you continue it. Questions about your day, your calendar or today's weather are answered on the phone instead.
- **Tell me more.** Tap the button or ask, also for a story by its number. Gemini reads the page of the story and explains it in three or four sentences. If it couldn't open the page, JARVIS says that it only has the headline and summary. You can ask follow-up questions.
- **In your own words.** With a Gemini key, "I'm bored of the markets" works too, and so does "start at 8 tomorrow" or "no news on Sundays". JARVIS says a new schedule back and saves it only after you say or tap yes.
- **Keeps checking.** If the digest is late, JARVIS says so once and checks again every 15 minutes for four and a half hours, until 2:00 PM by default.
- **Doesn't interrupt the day.** News that arrives more than an hour after the first check shows a quiet "tap to play" notification instead of speaking.
- **Your time and days.** The first check can be any time from 5:00 AM to 6:00 PM, India time, on the weekdays you pick. The other limits move with it.
- **Full-screen alarm.** On a locked phone, the scheduled brief turns the screen on and shows the time, the section being read, and big Pause and Stop buttons. The phone stays locked.
- **Lock screen controls.** The notification has Pause, Resume and Stop too. Resuming starts the current sentence again.
- **Phone setup.** Lists what the phone has to allow, marks what is done and opens the right settings page for the rest.
- **Voice picker.** Lists the English voices on the phone that work offline, British ones first, with a sample of each.
- **Play now.** Downloads and reads today's brief on demand.
- **Check log.** Shows the last 14 days of checks: when each was due, how late it fired and what happened.

## How it works

```mermaid
flowchart TD
    alarm["Android alarm<br/>(setAlarmClock)"] --> receiver["AlarmReceiver"]
    receiver -->|"sets the next alarm too"| alarm
    receiver --> service["JarvisSessionService<br/>foreground service"]
    service -->|"1. sets the next alarm"| alarm
    service -->|"2. is today's news up?"| checker["NewsChecker<br/>reads only the date"]
    service -->|"3. build the script"| engine["Background Flutter engine<br/>NewsBriefSkill"]
    checker --> digest[("latest.json<br/>news digest")]
    engine --> digest
    weather[("Open-Meteo<br/>weather")] --> engine
    calendar[("Phone calendar")] --> engine
    engine -->|"writes"| script[("script.json")]
    script -->|"4. reads"| service
    service -->|"phone is locked"| screen["AlarmActivity<br/>full-screen alarm"]
    service --> speech["Chime and TextToSpeech<br/>on the alarm volume"]
```

1. `AlarmReceiver` sets the next alarm, then starts the service.
2. The service sets the next alarm again before doing anything else. Whichever part fails, the schedule goes on.
3. `NewsChecker` reads just the `date` field of the digest to see whether today's edition is out.
4. If it is, a Flutter engine without a screen runs the same Dart skill as **Play now**. It writes `script.json` and shuts down.
   At the same time it asks for the weather and today's events, with five seconds for each. Whatever isn't there in time is left out, and the news plays anyway.
5. The service reads that file and speaks it, one sentence at a time.
6. If the phone is locked, the session notification also opens `AlarmActivity` over the lock screen. The activity only follows the service, so the brief plays the same without it.

### What each check does

Times are India time (`Asia/Kolkata`), whatever the phone's time zone. This is the default schedule. With another first check, every row moves along.

| Check | News is out | Not out yet | No internet |
| --- | --- | --- | --- |
| 9:30 | Reads it aloud | Says so once | Says so once |
| 9:45 to 10:30 | Reads it aloud | Silent | Silent |
| 10:45 to 2:00 PM | Notification only | Silent | Silent |

JARVIS plays or announces the scheduled brief at most once a day, then moves on to the next chosen day. These rules live in [`BriefSchedule.kt`](android/app/src/main/kotlin/dev/dhruv/jarvis/BriefSchedule.kt), which has no Android code in it and is unit tested.

### Between Dart and Kotlin

The two sides share one `MethodChannel`, `jarvis/core`, and the script. Dart is the only writer of `files/brief/script.json`, and Kotlin only reads it. **My day** has a file of its own in the same shape, `day.json`, so it never replaces a brief that is waiting to be played. A third file, `stories.json`, keeps the title, summary, source and link of each story for questions. Only Dart reads that one.

```json
{
  "version": 1,
  "date": "2026-12-30",
  "generated_at": "...",
  "utterances": [
    { "section": "Greeting", "text": "Dhruv, today's news brief is ready." },
    { "section": "AI & Tech", "text": "...", "story": 1 }
  ]
}
```

Each utterance is spoken separately, which is what makes pausing and resuming by sentence possible. `story` numbers the stories through the whole brief, so "next" and "repeat" know where one begins. It is optional: without it, they move by section. Kotlin refuses a script with another version or another day's date.

## Getting started

### You need

- Flutter 3.50 or later (Dart 3.14.4)
- Android SDK, and JDK 17 or later
- A phone or emulator with Android 8.0 (API 26) or later, and a text-to-speech engine with an English voice

### Build and install

```bash
git clone https://github.com/dhruvladani04/jarvis_mobile_app.git
cd jarvis_mobile_app
flutter pub get

# For most phones
flutter build apk --release --split-per-abi --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

For an x86-64 emulator, use `android-x64` and install `app-x86_64-release.apk`.

Release builds are signed with the debug key for now. That is fine for installing the app yourself, but it needs a real signing key before it goes to anyone else.

### Set up the phone

**Phone setup** opens by itself the first time, and again from **Settings**. Each step shows **Done** or a button:

| Step | Why |
| --- | --- |
| Notifications | Shows the brief with its Pause and Stop buttons |
| Exact alarms | Starts the brief on time. Only Android 12 asks for this |
| Full-screen alarm | Shows JARVIS on the locked phone. Only Android 14 and later ask for this |
| Battery | Choose **Unrestricted** or **Don't optimize**, so the check runs overnight |
| Voice | Listen to a few and choose one. If there are no British voices, the screen explains how to download them |
| Calendar | Optional. Reads out today's events, which never leave the phone |
| OnePlus | Two settings that Android can't report, so you tick them yourself. Only shown on OnePlus phones |

You can skip any of it. The home screen keeps a warning while notifications, exact alarms or the battery setting are missing.

Then turn on **Morning brief**. To try it, open **Settings > Testing > Test schedule**, start it and lock the phone. The first check fires in two minutes.

### Ask questions

This part needs a Gemini API key. Make one at [Google AI Studio](https://aistudio.google.com/apikeys), in a project **without billing**, so it can't cost anything. Paste it in **Settings > Gemini**, tap **Save** and then **Test**.

On the free tier, Google may use what you ask to improve its products. A question goes out with the last six questions and answers, the date, the headlines of the brief, where you are in it, and its time and days. Your calendar never does. JARVIS doesn't search the web, so it says when it can't look something up.

## Project structure

```text
lib/
  main.dart                  Starts the app
  background.dart            Entry point for the engine without a screen
  core/
    skill.dart               Skill, Script and Segment
    skill_registry.dart      Finds a skill by id
    script_store.dart        Writes script.json, day.json and stories.json
    jarvis_channel.dart      Dart side of the channel
    clock.dart               Times and days in words
    command_rules.dart       Finds a command in plain words, without internet
    microphone.dart          Listens once, with the phone's speech recognition
    assistant.dart           Acts on what you say or type
    ask_jarvis.dart          Asks Gemini, checks what it suggests and remembers six turns
    gemini_client.dart       Calls Gemini, and the only place with the model's name
  skills/day/
    weather_client.dart      City search and today's weather from Open-Meteo
    day_briefing_skill.dart  Turns the weather and events into sentences
  skills/news/
    digest_client.dart       Downloads the digest, with a backup address
    digest.dart              Parses it
    news_script.dart         Turns stories into sentences worth hearing
    news_brief_skill.dart    Ties the three together
  ui/
    home_screen.dart         Play now, My day, the morning switch and the warning
    talk_section.dart        The microphone and the text box
    settings_screen.dart     Puts the sections below on one screen
    schedule_section.dart    First check time and days
    voice_picker.dart        Voices, with samples
    city_section.dart        The city for the weather
    gemini_section.dart      Saves, tests and removes the Gemini key
    check_log.dart           The last 14 days
    testing_section.dart     Test schedule and test alarms
    setup_screen.dart        What the phone has to allow
    status_loader.dart       Loads the state from Kotlin for each screen

android/app/src/main/kotlin/dev/dhruv/jarvis/
  JarvisSessionService.kt    Runs checks, speaks, shows the controls
  AlarmActivity.kt           Full-screen alarm over the lock screen
  BriefSchedule.kt           When to check and what to do (no Android code)
  ScheduleStore.kt           Saved schedule and its next alarm
  AlarmScheduler.kt          Wraps AlarmManager
  AlarmReceiver.kt           Sets the next check and starts the service
  BootReceiver.kt            Sets the next check again after a restart
  NewsChecker.kt             Checks the digest's date
  BackgroundBrief.kt         Runs the Flutter engine without a screen
  BriefScript.kt             Reads script.json and day.json
  StoryMoves.kt              Where next, repeat and skip go (no Android code)
  DayCalls.kt                The channel calls for the day briefing
  DayEvents.kt               What is left of today (no Android code)
  CalendarReader.kt          Reads the phone's calendar
  CityStore.kt               The chosen city
  GeminiKeyStore.kt          The Gemini key, encrypted with the Android Keystore
  CheckLog.kt                14-day history
  VoiceCatalog.kt            Lists voices and plays samples
  VoiceStore.kt              The chosen voice
  PhoneSetup.kt              Checks phone settings and opens their pages
  SetupStore.kt              Setup seen, and the OnePlus ticks
  MainActivity.kt            Kotlin side of the channel
```

## Design decisions

**Kotlin for the alarm, Dart for the content.** When the alarm fires, the app's process may not exist. Native code can start a foreground service and speak straight away. Everything about what to say stays in Dart, where it is easy to test.

**`setAlarmClock()` for every check.** Android doesn't delay these alarms in Doze, and an exact alarm is allowed to start a foreground service from the background. WorkManager makes neither promise about exact times. The cost is an alarm icon in the status bar.

**One alarm per check.** Nothing keeps running between checks. The app wakes, looks, and stops.

**One news parser.** Kotlin reads only the date. Running the Dart skill in a background engine is more work than parsing the digest again in Kotlin, but it means the scheduled brief and Play now can never drift apart.

**Kotlin keeps the settings.** The time, days, voice, city and setup are saved once, on the Kotlin side, because the alarm needs them when Flutter isn't running. The screens read them through the channel and keep no copy.

**The microphone belongs to the app's screen.** JARVIS listens once per tap and only while the app is open. The service and the background engine can't listen at all: the engine runs without plugins.

**The calendar stays on the phone.** Kotlin reads the events and Dart puts them in the script, which is private to the app. Titles are only ever spoken: they never go into a log, a notification or the lock screen. Gemini only gets text from `stories.json`, which has nothing from the calendar in it, and a test proves that an event title never gets into a request.

**A web page can't give orders.** The call that reads a page has no other tools, and its answer is only spoken and shown. JARVIS also checks in Gemini's reply that the page was really opened, instead of trusting the answer. Many links in the digest are Google News redirects, so it uses the first direct link of a story.

**The Gemini key.** It is encrypted with a key that the Android Keystore never gives out, sent in a header and never in an address, and never shown or logged. The key and the briefs are left out of Android backups. The morning brief never uses Gemini.

**Gemini suggests, Dart decides.** One call gives either an action from a fixed list or an answer, in a JSON schema. Dart checks every value before anything happens, and asks again if something doesn't fit. The plain commands are matched first, so they never need a key or a call. A yes is understood on the phone, so Gemini can't confirm its own suggestion. Kotlin applies the limits of the schedule and works out the day it starts.

**An answer goes in between.** While JARVIS answers, the service keeps the brief's place. Afterwards the brief is paused again, and the pause ends after 30 minutes like any other.

**A native alarm screen.** `AlarmActivity` is plain Android views, so it opens at once and needs no Flutter engine. JARVIS asks for it only when the phone is locked or its screen is off. While you're using the phone, you get a normal pop-up notification.

**The alarm audio stream.** The brief follows the alarm volume, so a muted media volume doesn't silence it.

**Restarts only set alarms.** From Android 15, an app may not start a `mediaPlayback` service at boot, so `BootReceiver` sets the next check and does nothing else.

### Permissions

| Permission | Why |
| --- | --- |
| `USE_EXACT_ALARM` | Exact alarms on Android 13 and later |
| `SCHEDULE_EXACT_ALARM` | The same on Android 12 and 12L |
| `POST_NOTIFICATIONS` | Lock screen controls and "tap to play" |
| `USE_FULL_SCREEN_INTENT` | The alarm on the locked phone |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Speaking with the app closed |
| `WAKE_LOCK` | Keeps the processor awake while speaking |
| `RECEIVE_BOOT_COMPLETED` | Sets the next check again after a restart |
| `INTERNET` | Downloads the digest and the weather, and asks Gemini |
| `RECORD_AUDIO` | The microphone button. Asked for at the first tap |
| `READ_CALENDAR` | Today's events in the day briefing. Optional |

## When things go wrong

| Problem | What JARVIS does |
| --- | --- |
| Main digest address is down | Tries the backup address |
| Connection is slow to wake up | Scheduled checks and downloads try three times, five seconds apart. Play now tries once, so you see the problem straight away |
| Android refuses to start the service | Notes it in the check log. The next check is already set |
| The weather or the calendar fails, or takes longer than five seconds | Leaves it out and reads the rest |
| Yesterday's digest is still up | Treats it as not out yet, and never reads it as today's |
| An old notification is tapped the next day | Says the brief is out of date and doesn't play it. The next day's checks also remove it |
| Notifications are turned off | Notes in the check log that the brief was ready |
| Full-screen alarms aren't allowed | Reads the brief with the normal notification |
| A phone doesn't have one of the settings pages | Opens the app's own settings page |
| You change the time after today's brief played | Says so, and starts the new time on the next chosen day |
| There is no speech recognition, or the microphone isn't allowed | Says so on the screen. The text box does the same |
| Gemini has no key, no internet, no free questions left or no answer, or takes longer than 20 seconds | Says which in one sentence. A server error is tried once more |
| Gemini suggests something that JARVIS can't do | Does nothing and asks you to say it in another way |
| You want another time for one day only | Says that it can only change the schedule for every week |
| The chosen voice was removed | Uses the default voice and says so in the notification |
| The speech engine hangs | Stops after a time limit and shows a notification |
| A call takes the audio | Pauses, then resumes after the call |
| Another app starts playing | Pauses. Resume it yourself, or it ends after 30 minutes |
| A paused brief is forgotten | Ends it after 30 minutes. If the phone was asleep, the next check ends it |
| A check or test alarm is due while JARVIS is busy | Skips it and says so in the log |
| The phone restarts | Sets the next check again once the phone is unlocked |
| The app is force-stopped | Android removes its alarms. Opening the app restores the next check |

To follow a session live:

```bash
adb logcat -s JARVIS
```

## Testing

```bash
flutter test       # Skills, script cleaning, commands, questions, storage and screens
dart analyze
```

The Kotlin rules for the schedule, the calendar and moving between stories have their own tests. Gradle needs JDK 17 or later, and the one that comes with Android Studio works. If your `JAVA_HOME` points to an older version, change it for one terminal only. In PowerShell on Windows:

```powershell
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
cd android
.\gradlew testDebugUnitTest
```

The Gradle wrapper appears after the first Flutter build.

Alarms, speech, restarts and the full-screen alarm need a device or emulator. **Test schedule**, under **Settings > Testing**, runs the real code on a fast clock: the first check after two minutes, then one every minute. It can pretend that the news is missing for two checks, or that it's already past 10:30. It has its own settings and alarms, so it never changes the real schedule.

## Changing it

| To change | Edit |
| --- | --- |
| The name in the greeting | `lib/skills/news/news_script.dart`, and the voice sample in `VoiceCatalog.kt` |
| Stories per section | `storiesPerSection` in `lib/skills/news/news_script.dart` |
| Time and days of the checks | The Settings screen. The defaults and limits are in `BriefSchedule.kt` |
| How often and how long to check | `DayChecks` in `BriefSchedule.kt` |
| The Gemini model | `model` in `lib/core/gemini_client.dart` |
| The news source | The addresses in both `digest_client.dart` and `NewsChecker.kt` |

A news source has to be a JSON file in this shape, with `date` as today's date in India:

```json
{
  "date": "2026-12-30",
  "generated_at": "...",
  "sectors": [
    {
      "name": "AI & Tech",
      "count": 42,
      "top": [
        {
          "title": "...", "summary": "...", "source": "...", "topic": "...",
          "url": "...", "also_links": [{ "url": "..." }]
        }
      ]
    }
  ]
}
```

`topic`, `url` and `also_links` are optional. The links are for **Tell me more**. Stories in a section that share one are about the same event, and only the first of them is read. Agency codes, contact details and summaries that repeat the title are left out by `news_script.dart`.

### Adding a skill

A skill only produces text. It never touches the alarm or the speech engine:

```dart
class QuoteSkill implements Skill {
  @override
  String get id => 'quote';

  @override
  String get displayName => 'Quote of the day';

  @override
  Future<Script> prepare(SkillContext ctx) async => Script(
    date: ctx.todayInIndia,
    generatedAt: ctx.now.toIso8601String(),
    segments: const [
      Segment('Quote', ['Well begun is half done.']),
    ],
  );
}
```

Register it in `main()`, and give it a button or another trigger. `DayBriefingSkill` shows both ways: it has its own button, and the news brief includes it.

## Status and roadmap

- [x] Alarm that speaks on a locked phone
- [x] News brief with Play now
- [x] Voice picker, background build and 9:30 schedule
- [x] Settings screen, phone setup and full-screen alarm
- [x] Day briefing with the weather and the calendar
- [x] Voice controls and a text box
- [x] Questions, **Tell me more** and your own words, with Gemini. Tested with made-up replies, not yet with a real key
- [ ] Phone tests: the overnight schedule, the setup and the full-screen alarm have only been tested on an emulator so far. Real speech through the microphone hasn't been tested at all

Ideas for later: a market brief.
