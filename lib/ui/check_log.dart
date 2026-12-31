import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import '../core/clock.dart';

/// What each check of the last 14 days did.
class CheckLog extends StatefulWidget {
  const CheckLog({super.key, required this.jarvis, required this.status});

  final JarvisChannel jarvis;
  final JarvisStatus status;

  @override
  State<CheckLog> createState() => _CheckLogState();
}

class _CheckLogState extends State<CheckLog> {
  bool _open = false;
  List<CheckEntry>? _log;

  @override
  void didUpdateWidget(CheckLog old) {
    super.didUpdateWidget(old);
    // The status was reloaded, so the log may have changed too.
    if (_open && old.status != widget.status) _load();
  }

  Future<void> _load() async {
    List<CheckEntry>? log;
    try {
      log = await widget.jarvis.getCheckLog();
    } on PlatformException {
      log = null;
    }
    if (mounted) setState(() => _log = log);
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Check log'),
    subtitle: const Text('Last 14 days'),
    onExpansionChanged: (open) {
      _open = open;
      if (open) _load();
    },
    children: [
      if (_log?.isEmpty ?? true)
        const ListTile(title: Text('Nothing yet'))
      else
        for (final entry in _log!) _row(entry),
    ],
  );

  static Widget _row(CheckEntry entry) {
    final late = entry.fired.difference(entry.planned).inMilliseconds / 1000;
    final played = entry.played;
    return ListTile(
      title: Text(
        '${dayAndClock(entry.planned)}${entry.isTest ? ' (test)' : ''}',
      ),
      subtitle: Text(
        '${entry.result}\n'
        'Fired ${late.toStringAsFixed(1)} s late'
        '${played == null ? '' : ', played at ${clock(played)}'}',
      ),
    );
  }
}
