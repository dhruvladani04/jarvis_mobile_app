import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';

/// For screens that show what Kotlin knows. Loads the status when the screen
/// opens and when you come back to it, and every second while JARVIS speaks.
mixin StatusLoader<T extends StatefulWidget> on State<T> {
  JarvisChannel get jarvis;

  late final AppLifecycleListener _lifecycle;
  Timer? _sessionPoll;
  JarvisStatus? status;
  String? error;

  /// Completes when the first status is there.
  late final Future<void> firstLoad;

  SessionState get session => status?.session ?? SessionState.idle;

  @override
  void initState() {
    super.initState();
    // Coming back from a permission dialog or the lock screen can change the status.
    _lifecycle = AppLifecycleListener(onResume: refresh);
    firstLoad = refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _sessionPoll?.cancel();
    super.dispose();
  }

  Future<void> refresh() => run(() async {});

  /// Runs a channel call, then reloads the status and shows any error on screen.
  Future<void> run(Future<void> Function() action) async {
    String? newError;
    JarvisStatus? newStatus;
    try {
      await action();
    } on PlatformException catch (e) {
      newError = e.message ?? e.code;
    }
    try {
      newStatus = await jarvis.getStatus();
    } on PlatformException catch (e) {
      newError ??= e.message ?? e.code;
    }
    if (!mounted) return;
    setState(() {
      status = newStatus ?? status;
      error = newError;
    });
    _followSession();
  }

  /// Opens another screen, and reloads the status when you come back.
  Future<void> open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await refresh();
  }

  /// A list with the last error above it, so it can be seen from anywhere in
  /// the list.
  Widget listWithError(List<Widget> children) => Column(
    children: [
      if (error case final error?) ErrorRow(error) else const SizedBox(),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: children),
      ),
    ],
  );

  void _followSession() {
    if (session == SessionState.idle) {
      _sessionPoll?.cancel();
      _sessionPoll = null;
    } else {
      _sessionPoll ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => refresh(),
      );
    }
  }
}

/// The last thing that went wrong.
class ErrorRow extends StatelessWidget {
  const ErrorRow(this.error, {super.key});

  final String error;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.error_outline),
    title: Text(error),
    textColor: Theme.of(context).colorScheme.error,
  );
}
