import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';

/// Lets you listen to the phone's offline English voices and choose one.
class VoicePicker extends StatefulWidget {
  const VoicePicker({super.key, required this.jarvis, this.startOpen = false});

  final JarvisChannel jarvis;
  final bool startOpen;

  @override
  State<VoicePicker> createState() => _VoicePickerState();
}

class _VoicePickerState extends State<VoicePicker> {
  late final AppLifecycleListener _lifecycle;
  late bool _open = widget.startOpen;
  List<JarvisVoice>? _voices;
  String? _chosen;
  String? _trying;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Coming back from the phone's settings, there may be new voices.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_open) _load();
      },
    );
    if (_open) _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() => _run(() async {
    final (:voices, :chosen) = await widget.jarvis.listVoices();
    _voices = voices;
    _chosen = chosen;
  });

  Future<void> _try(String name) async {
    setState(() => _trying = name);
    await _run(() => widget.jarvis.tryVoice(name));
    // Another voice may have been tried before this one finished.
    if (mounted && _trying == name) setState(() => _trying = null);
  }

  Future<void> _choose(String? name) => _run(() async {
    await widget.jarvis.chooseVoice(name);
    _chosen = name;
  });

  Future<void> _run(Future<void> Function() action) async {
    String? error;
    try {
      await action();
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
    }
    if (mounted) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Voice'),
    subtitle: const Text('Listen and choose how JARVIS sounds'),
    initiallyExpanded: widget.startOpen,
    onExpansionChanged: (open) {
      _open = open;
      if (open) _load();
    },
    children: [
      if (_error case final error?)
        ListTile(
          leading: const Icon(Icons.error_outline),
          title: Text(error),
          textColor: Theme.of(context).colorScheme.error,
        ),
      if (_voices case final voices?)
        ..._voiceRows(voices)
      else if (_error == null)
        const ListTile(title: Text('Looking for voices…')),
    ],
  );

  List<Widget> _voiceRows(List<JarvisVoice> voices) {
    final chosen = _chosen;
    final numbers = <String, int>{};
    return [
      if (!voices.any((voice) => voice.british))
        const ListTile(
          title: Text('No offline British voices yet'),
          subtitle: Text(
            '1. Tap "Open text-to-speech settings" below.\n'
            '2. Tap the gear next to the Google speech engine.\n'
            '3. Tap "Install voice data", then "English (United Kingdom)".\n'
            '4. Tap the download arrow (about 20 MB), then come back when it is done.',
          ),
        ),
      TextButton(
        onPressed: () => _run(widget.jarvis.openVoiceSettings),
        child: const Text('Open text-to-speech settings'),
      ),
      if (chosen != null && !voices.any((voice) => voice.name == chosen))
        ListTile(
          leading: const Icon(Icons.warning_amber),
          title: const Text('Your chosen voice is missing'),
          subtitle: Text('Using the default voice instead of $chosen'),
        ),
      _row(
        title: "Phone's default voice",
        selected: chosen == null,
        onTap: () => _choose(null),
      ),
      for (final voice in voices)
        _row(
          title:
              '${voice.british ? 'British' : voice.country} '
              '${numbers.update(voice.country, (n) => n + 1, ifAbsent: () => 1)}',
          subtitle: voice.name,
          selected: voice.name == chosen,
          onTap: () => _choose(voice.name),
          trailing: TextButton(
            onPressed: () => _try(voice.name),
            child: Text(_trying == voice.name ? 'Playing' : 'Try'),
          ),
        ),
    ];
  }

  static Widget _row({
    required String title,
    String? subtitle,
    required bool selected,
    required VoidCallback onTap,
    Widget? trailing,
  }) => ListTile(
    leading: Icon(
      selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
    ),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    selected: selected,
    onTap: onTap,
    trailing: trailing,
  );
}
