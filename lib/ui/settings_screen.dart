import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import 'check_log.dart';
import 'city_section.dart';
import 'gemini_section.dart';
import 'schedule_section.dart';
import 'setup_screen.dart';
import 'status_loader.dart';
import 'testing_section.dart';
import 'voice_picker.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.jarvis});

  final JarvisChannel jarvis;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with StatusLoader {
  @override
  JarvisChannel get jarvis => widget.jarvis;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: listWithError([
      if (status case final status?) ...[
        ScheduleSection(jarvis: jarvis, status: status, run: run),
        VoicePicker(jarvis: jarvis),
        CitySection(jarvis: jarvis, status: status, open: open),
        GeminiSection(jarvis: jarvis, status: status, open: open),
        CheckLog(jarvis: jarvis, status: status),
        ListTile(
          title: const Text('Phone setup'),
          subtitle: const Text('What the phone needs to allow'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(SetupScreen(jarvis: jarvis)),
        ),
        TestingSection(jarvis: jarvis, status: status, run: run),
      ],
    ]),
  );
}
