import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ask_jarvis.dart';
import '../core/gemini_client.dart';
import '../core/jarvis_channel.dart';
import '../core/script_store.dart';

/// Shows whether there is a Gemini key, and opens the screen to change it.
class GeminiSection extends StatelessWidget {
  const GeminiSection({
    super.key,
    required this.jarvis,
    required this.status,
    required this.open,
  });

  final JarvisChannel jarvis;
  final JarvisStatus status;

  /// Opens another screen, and reloads the status afterwards.
  final Future<void> Function(Widget screen) open;

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('Gemini'),
    subtitle: Text(
      status.geminiKeySaved ? 'Key saved' : 'Add a key to ask questions',
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () =>
        open(GeminiScreen(jarvis: jarvis, keySaved: status.geminiKeySaved)),
  );
}

/// Pastes, tests and removes the key. A saved key is never shown again.
class GeminiScreen extends StatefulWidget {
  const GeminiScreen({
    super.key,
    required this.jarvis,
    required this.keySaved,
    this.gemini,
  });

  final JarvisChannel jarvis;
  final bool keySaved;

  /// Only given in tests.
  final GeminiClient? gemini;

  @override
  State<GeminiScreen> createState() => _GeminiScreenState();
}

class _GeminiScreenState extends State<GeminiScreen> {
  late final _ask = AskJarvis(
    jarvis: widget.jarvis,
    store: ScriptStore(jarvis: widget.jarvis),
    gemini: widget.gemini,
  );
  final _key = TextEditingController();
  late bool _saved = widget.keySaved;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String message;
    try {
      message = await action();
    } on GeminiException catch (e) {
      message = e.message;
    } on PlatformException catch (e) {
      message = e.message ?? e.code;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  Future<String> _save() async {
    final key = _key.text.trim();
    // Anything else can't go into a header.
    if (!RegExp(r'^[\x21-\x7E]{20,200}$').hasMatch(key)) {
      return "That doesn't look like a Gemini key.";
    }
    await widget.jarvis.saveGeminiKey(key);
    _key.clear();
    _saved = true;
    return 'Key saved';
  }

  Future<String> _test() async {
    await _ask.testKey();
    return 'The key works.';
  }

  Future<String> _remove() async {
    await widget.jarvis.removeGeminiKey();
    _saved = false;
    return 'Key removed';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gemini')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_saved)
          const ListTile(
            leading: Icon(Icons.check_circle_outline),
            title: Text('Key saved'),
          ),
        TextField(
          controller: _key,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: _saved ? 'Paste another key' : 'Paste your key',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: _busy ? null : () => _run(_save),
                child: const Text('Save'),
              ),
              if (_saved) ...[
                OutlinedButton(
                  onPressed: _busy ? null : () => _run(_test),
                  child: const Text('Test'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _run(_remove),
                  child: const Text('Remove'),
                ),
              ],
            ],
          ),
        ),
        if (_message case final message?) ListTile(title: Text(message)),
        const ListTile(
          subtitle: Text(
            'Make a key at aistudio.google.com, in a project without billing, '
            "so it can't cost anything. It is encrypted on this phone. "
            'Gemini gets your question, the last few questions and answers, '
            'the date, the news headlines and the time and days of your brief, '
            'but never your calendar. On the free tier, Google may use them to improve its products.',
          ),
        ),
      ],
    ),
  );
}
