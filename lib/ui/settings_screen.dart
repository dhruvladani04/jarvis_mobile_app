import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import 'check_log.dart';
import 'schedule_section.dart';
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
    body: Column(
      children: [
        // Outside the list, so it can be seen from anywhere in it.
        if (error case final error?) ErrorRow(error) else const SizedBox(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (status case final status?) ...[
                ScheduleSection(jarvis: jarvis, status: status, run: run),
                VoicePicker(jarvis: jarvis),
                CheckLog(jarvis: jarvis, status: status),
                TestingSection(jarvis: jarvis, status: status, run: run),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
