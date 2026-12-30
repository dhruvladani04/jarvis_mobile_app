# JARVIS

A personal Android assistant that reads the morning news aloud at 9:30, even when the phone is locked and the app is closed.

Flutter builds the screens and the text. A small Kotlin layer handles everything that has to work while Flutter isn't running: alarms, speech and restarts. There is no backend and no account. Speech is generated on the phone.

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

- **Morning brief.** Plays a chime, then reads the top three stories from each section of the day's [news digest](https://github.com/dhruvladani04/news-digest). It takes about 3 to 5 minutes.
- **Keeps checking.** If the digest is late, JARVIS says so once and checks again every 15 minutes until 2:00 PM.
- **Doesn't interrupt the day.** News that arrives after 10:30 shows a quiet "tap to play" notification instead of speaking.
- **Lock screen controls.** Pause, Resume and Stop. Resuming starts the current sentence again.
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
    engine -->|"writes"| script[("script.json")]
    script -->|"4. reads"| service
    service --> speech["Chime and TextToSpeech<br/>on the alarm volume"]
```

1. `AlarmReceiver` sets the next alarm, then starts the service.
2. The service sets the next alarm again before doing anything else. Whichever part fails, the schedule goes on.
3. `NewsChecker` reads just the `date` field of the digest to see whether today's edition is out.
4. If it is, a Flutter engine without a screen runs the same Dart skill as **Play now**. It writes `script.json` and shuts down.
5. The service reads that file and speaks it, one sentence at a time.

### What each check does

Times are India time (`Asia/Kolkata`), whatever the phone's time zone.

| Check | News is out | Not out yet | No internet |
| --- | --- | --- | --- |
| 9:30 | Reads it aloud | Says so once | Says so once |
| 9:45 to 10:30 | Reads it aloud | Silent | Silent |
| 10:45 to 2:00 PM | Notification only | Silent | Silent |

JARVIS plays or announces the scheduled brief at most once a day, then moves on to the next morning. These rules live in [`BriefSchedule.kt`](android/app/src/main/kotlin/dev/dhruv/jarvis/BriefSchedule.kt), which has no Android code in it and is unit tested.

### Between Dart and Kotlin

The two sides share one `MethodChannel`, `jarvis/core`, and one file. Dart is the only writer of `files/brief/script.json`, and Kotlin only reads it:

```json
{
  "version": 1,
  "date": "2026-12-30",
  "generated_at": "...",
  "utterances": [
    { "section": "Greeting", "text": "Dhruv, today's news brief is ready." }
  ]
}
```

Each utterance is spoken separately, which is what makes pausing and resuming by sentence possible. Kotlin refuses a script with another version or another day's date.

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

1. Open JARVIS and allow notifications.
2. Set its battery use to **Unrestricted** in Android's settings. Some manufacturers, OnePlus among them, stop background apps overnight without this.
3. Open **Voice**, listen to a few and choose one. If there are no British voices, the screen explains how to download them.
4. Turn on **Morning brief**.
5. Try it with **Test schedule**: start it, lock the phone, and the first check fires in two minutes.

## Project structure

```text
lib/
  main.dart                  Home screen
  background.dart            Entry point for the engine without a screen
  core/
    skill.dart               Skill, Script and Segment
    skill_registry.dart      Finds a skill by id
    script_store.dart        Writes script.json
    jarvis_channel.dart      Dart side of the channel
  skills/news/
    digest_client.dart       Downloads the digest, with a backup address
    digest.dart              Parses it
    news_script.dart         Turns stories into sentences worth hearing
    news_brief_skill.dart    Ties the three together
  ui/                        Schedule, check log and voice picker

android/app/src/main/kotlin/dev/dhruv/jarvis/
  JarvisSessionService.kt    Runs checks, speaks, shows the controls
  BriefSchedule.kt           When to check and what to do (no Android code)
  ScheduleStore.kt           Saved schedule and its next alarm
  AlarmScheduler.kt          Wraps AlarmManager
  AlarmReceiver.kt           Sets the next check and starts the service
  BootReceiver.kt            Sets the next check again after a restart
  NewsChecker.kt             Checks the digest's date
  BackgroundBrief.kt         Runs the Flutter engine without a screen
  BriefScript.kt             Reads script.json
  CheckLog.kt                14-day history
  VoiceCatalog.kt            Lists voices and plays samples
  MainActivity.kt            Kotlin side of the channel
```

## Design decisions

**Kotlin for the alarm, Dart for the content.** When the alarm fires, the app's process may not exist. Native code can start a foreground service and speak straight away. Everything about what to say stays in Dart, where it is easy to test.

**`setAlarmClock()` for every check.** Android doesn't delay these alarms in Doze, and an exact alarm is allowed to start a foreground service from the background. WorkManager makes neither promise about exact times. The cost is an alarm icon in the status bar.

**One alarm per check.** Nothing keeps running between checks. The app wakes, looks, and stops.

**One news parser.** Kotlin reads only the date. Running the Dart skill in a background engine is more work than parsing the digest again in Kotlin, but it means the scheduled brief and Play now can never drift apart.

**The alarm audio stream.** The brief follows the alarm volume, so a muted media volume doesn't silence it.

**Restarts only set alarms.** From Android 15, an app may not start a `mediaPlayback` service at boot, so `BootReceiver` sets the next check and does nothing else.

### Permissions

| Permission | Why |
| --- | --- |
| `USE_EXACT_ALARM` | Exact alarms on Android 13 and later |
| `SCHEDULE_EXACT_ALARM` | The same on Android 12 and 12L |
| `POST_NOTIFICATIONS` | Lock screen controls and "tap to play" |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Speaking with the app closed |
| `WAKE_LOCK` | Keeps the processor awake while speaking |
| `RECEIVE_BOOT_COMPLETED` | Sets the next check again after a restart |
| `INTERNET` | Downloads the digest |

## When things go wrong

| Problem | What JARVIS does |
| --- | --- |
| Main digest address is down | Tries the backup address |
| Connection is slow to wake up | Scheduled checks and downloads try three times, five seconds apart. Play now tries once, so you see the problem straight away |
| Android refuses to start the service | Notes it in the check log. The next check is already set |
| Yesterday's digest is still up | Treats it as not out yet, and never reads it as today's |
| An old notification is tapped the next day | Says the brief is out of date and doesn't play it. The next day's checks also remove it |
| Notifications are turned off | Notes in the check log that the brief was ready |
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
flutter test       # Skills, script cleaning, storage and screens
dart analyze
```

The Kotlin schedule rules have their own tests. Gradle needs JDK 17 or later, and the one that comes with Android Studio works. If your `JAVA_HOME` points to an older version, change it for one terminal only. In PowerShell on Windows:

```powershell
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
cd android
.\gradlew testDebugUnitTest
```

The Gradle wrapper appears after the first Flutter build.

Alarms, speech and restarts need a device or emulator. **Test schedule** on the home screen runs the real code on a fast clock: the first check after two minutes, then one every minute. It can pretend that the news is missing for two checks, or that it's already past 10:30. It has its own settings and alarms, so it never changes the real schedule.

## Changing it

| To change | Edit |
| --- | --- |
| The name in the greeting | `lib/skills/news/news_script.dart`, and the voice sample in `VoiceCatalog.kt` |
| Stories per section | `storiesPerSection` in `lib/skills/news/news_script.dart` |
| Time of the first check | `firstCheck` in `lib/ui/schedule_section.dart`, then turn the switch off and on |
| How often and how long to check | `DayChecks` in `BriefSchedule.kt` |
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
      "top": [{ "title": "...", "summary": "...", "source": "..." }]
    }
  ]
}
```

### Adding a skill

A skill only produces text. It never touches the alarm or the speech engine:

```dart
class WeatherSkill implements Skill {
  @override
  String get id => 'weather';

  @override
  String get displayName => 'Weather';

  @override
  Future<Script> prepare(SkillContext ctx) async => Script(
    date: ctx.todayInIndia,
    generatedAt: ctx.now.toIso8601String(),
    segments: const [
      Segment('Weather', ['It will be sunny today.']),
    ],
  );
}
```

Register it in `main()`. Play now and the schedule are still wired to the news brief, so a second skill also needs its own button or trigger.

## Status and roadmap

- [x] Alarm that speaks on a locked phone
- [x] News brief with Play now
- [x] Voice picker, background build and 9:30 schedule
- [ ] Overnight test of the schedule on a real phone (so far it has only been tested on an emulator)
- [ ] Settings screen, first-run setup and full-screen alarm

Ideas for later: voice commands, a calendar briefing and a market brief.
