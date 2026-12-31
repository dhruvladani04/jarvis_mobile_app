import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/assistant.dart';
import '../core/microphone.dart';

/// The microphone, and a text box that does exactly the same.
class TalkSection extends StatefulWidget {
  const TalkSection({
    super.key,
    required this.assistant,
    required this.microphone,
    required this.onChanged,
    this.canTellMore = false,
  });

  final Assistant assistant;
  final Microphone microphone;

  /// Called when JARVIS may have started or stopped reading.
  final Future<void> Function() onChanged;

  /// There is a story to say more about.
  final bool canTellMore;

  @override
  State<TalkSection> createState() => _TalkSectionState();
}

class _TalkSectionState extends State<TalkSection> {
  late final AppLifecycleListener _lifecycle;
  final _text = TextEditingController();
  bool _listening = false;
  bool _busy = false;

  /// What JARVIS heard, and the answer.
  String? _message;

  @override
  void initState() {
    super.initState();
    // It only listens while the app is on screen.
    _lifecycle = AppLifecycleListener(onHide: widget.microphone.cancel);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.microphone.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _listen() async {
    if (_listening) return widget.microphone.cancel();
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.assistant.pause();
      await widget.onChanged();
      if (!mounted) return;
      setState(() => _listening = true);
      final heard = await widget.microphone.listen(
        onPartial: (words) {
          if (mounted) setState(() => _message = words);
        },
      );
      if (mounted) setState(() => _listening = false);
      await _act(heard);
    } on MicrophoneException catch (e) {
      _finish(e.message);
    } on PlatformException catch (e) {
      _finish(e.message ?? e.code);
    }
  }

  Future<void> _send(String text) async {
    if (_busy || text.trim().isEmpty) return;
    setState(() => _busy = true);
    _text.clear();
    try {
      await _act(text);
    } on PlatformException catch (e) {
      _finish(e.message ?? e.code);
    }
  }

  Future<void> _act(String text) async {
    if (mounted) setState(() => _message = '“$text”\n…');
    final reply = await widget.assistant.act(text);
    await widget.onChanged();
    _finish(['“$text”', ?reply].join('\n'));
  }

  void _finish(String message) {
    if (!mounted) return;
    setState(() {
      _listening = false;
      _busy = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              textInputAction: TextInputAction.send,
              decoration: const InputDecoration(
                hintText: 'Tell or ask JARVIS something',
              ),
              onSubmitted: _send,
            ),
          ),
          IconButton.filled(
            onPressed: _busy && !_listening ? null : _listen,
            tooltip: _listening ? 'Stop listening' : 'Talk',
            icon: Icon(_listening ? Icons.stop : Icons.mic),
          ),
        ],
      ),
      if (widget.canTellMore)
        TextButton.icon(
          onPressed: _busy ? null : () => _send('Tell me more'),
          icon: const Icon(Icons.auto_stories_outlined),
          label: const Text('Tell me more'),
        ),
      if (_listening || _message != null)
        ListTile(
          title: Text(_message ?? 'Listening…'),
          leading: _listening ? const Icon(Icons.hearing) : null,
        ),
      if (widget.assistant.waitsForYes && !_busy)
        Row(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => _send('Yes'),
              child: const Text('Yes'),
            ),
            OutlinedButton(
              onPressed: () => _send('No'),
              child: const Text('No'),
            ),
          ],
        ),
    ],
  );
}
