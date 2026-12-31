import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import 'status_loader.dart';
import 'voice_picker.dart';

/// What the phone has to allow, each marked Done or with a button to change it.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.jarvis});

  final JarvisChannel jarvis;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> with StatusLoader {
  @override
  JarvisChannel get jarvis => widget.jarvis;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Phone setup')),
    body: listWithError([if (status case final status?) ..._steps(status)]),
  );

  List<Widget> _steps(JarvisStatus status) {
    // Without the calendar, which is optional.
    final allDone =
        status.notificationsAllowed &&
        status.exactAlarmsAllowed &&
        status.fullScreenAllowed &&
        status.batteryAllowed &&
        status.voiceChosen &&
        (!status.isOnePlus || status.onePlusBattery && status.onePlusRecents);
    return [
      _step(
        'Notifications',
        'Shows the brief with its Pause and Stop buttons',
        done: status.notificationsAllowed,
        button: 'Allow',
        onPressed: () => run(jarvis.requestNotifications),
      ),
      _step(
        'Exact alarms',
        'Starts the brief on time',
        done: status.exactAlarmsAllowed,
        button: 'Allow',
        onPressed: () => run(jarvis.openExactAlarms),
      ),
      _step(
        'Full-screen alarm',
        'Shows JARVIS on the locked phone while it reads',
        done: status.fullScreenAllowed,
        button: 'Allow',
        onPressed: () => run(jarvis.openFullScreen),
      ),
      _step(
        'Battery',
        'Lets the check run overnight. Find JARVIS in the list, then choose '
            '"Unrestricted" or "Don\'t optimize"',
        done: status.batteryAllowed,
        button: 'Open',
        onPressed: () => run(jarvis.openBattery),
      ),
      _step(
        'Voice',
        'How JARVIS sounds',
        done: status.voiceChosen,
        button: 'Choose',
        onPressed: () => open(
          Scaffold(
            appBar: AppBar(title: const Text('Voice')),
            body: ListView(
              children: [VoicePicker(jarvis: jarvis, startOpen: true)],
            ),
          ),
        ),
      ),
      _step(
        'Calendar (optional)',
        "Reads out what is left of today's events. They never leave the phone",
        done: status.calendarAllowed,
        button: 'Allow',
        onPressed: () => run(jarvis.requestCalendar),
      ),
      if (status.isOnePlus) ...[
        const ListTile(
          title: Text('OnePlus'),
          subtitle: Text(
            "JARVIS can't check these two, so tick them yourself. "
            'The menu names can differ on your phone.',
          ),
        ),
        _tick(
          'onePlusBattery',
          'Deep optimization or Adaptive battery is off',
          "In the phone's battery settings, if it has them",
          status.onePlusBattery,
        ),
        _tick(
          'onePlusRecents',
          'JARVIS is locked in Recents',
          'Open Recents, tap the menu on the JARVIS card, then Lock',
          status.onePlusRecents,
        ),
      ],
      const SizedBox(height: 16),
      FilledButton.tonal(
        onPressed: () =>
            Navigator.of(context).popUntil((route) => route.isFirst),
        child: Text(allDone ? 'Finish' : 'Skip for now'),
      ),
    ];
  }

  Widget _step(
    String title,
    String why, {
    required bool done,
    required String button,
    required VoidCallback onPressed,
  }) => ListTile(
    title: Text(title),
    subtitle: Text(why),
    trailing: done
        ? const Text('Done')
        : FilledButton(onPressed: onPressed, child: Text(button)),
  );

  Widget _tick(String name, String title, String how, bool on) =>
      CheckboxListTile(
        title: Text(title),
        subtitle: Text(how),
        value: on,
        onChanged: (value) => run(() => jarvis.tickSetup(name, value!)),
      );
}
