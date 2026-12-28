import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/ui/voice_picker.dart';
import 'package:material_ui/material_ui.dart';

class FakeJarvis extends JarvisChannel {
  FakeJarvis(this.voices, {this.chosen});

  final List<JarvisVoice> voices;
  String? chosen;
  final tried = <String>[];
  late final tryResult = Completer<void>();

  @override
  Future<({List<JarvisVoice> voices, String? chosen})> listVoices() async =>
      (voices: voices, chosen: chosen);

  @override
  Future<void> tryVoice(String name) {
    tried.add(name);
    return tryResult.future;
  }

  @override
  Future<void> chooseVoice(String? name) async => chosen = name;
}

const british = [
  JarvisVoice(name: 'gb-a', country: 'United Kingdom', british: true),
  JarvisVoice(name: 'gb-b', country: 'United Kingdom', british: true),
];
const indian = JarvisVoice(name: 'in-a', country: 'India', british: false);

void main() {
  Future<void> open(WidgetTester tester, FakeJarvis jarvis) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: VoicePicker(jarvis: jarvis)),
        ),
      ),
    );
    await tester.tap(find.text('Voice'));
    await tester.pumpAndSettle();
  }

  testWidgets('voices can be tried and chosen', (tester) async {
    final jarvis = FakeJarvis([...british, indian]);
    await open(tester, jarvis);
    expect(find.text('British 2'), findsOneWidget);
    expect(find.text('India 1'), findsOneWidget);
    expect(find.text('No offline British voices yet'), findsNothing);

    await tester.tap(find.text('Try').at(1));
    await tester.pump();
    expect(jarvis.tried, ['gb-b']);
    expect(find.text('Playing'), findsOneWidget);
    jarvis.tryResult.completeError(
      PlatformException(code: 'voice_failed', message: "It couldn't speak"),
    );
    await tester.pumpAndSettle();
    expect(find.text('Playing'), findsNothing);
    expect(find.text("It couldn't speak"), findsOneWidget);

    await tester.tap(find.text('British 2'));
    await tester.pumpAndSettle();
    expect(jarvis.chosen, 'gb-b');
    await tester.tap(find.text("Phone's default voice"));
    await tester.pumpAndSettle();
    expect(jarvis.chosen, isNull);
  });

  testWidgets('without British voices it explains how to get them', (
    tester,
  ) async {
    await open(tester, FakeJarvis([indian]));
    expect(find.text('No offline British voices yet'), findsOneWidget);
  });

  testWidgets('a missing chosen voice is pointed out', (tester) async {
    await open(tester, FakeJarvis([indian], chosen: 'gb-a'));
    expect(find.text('Your chosen voice is missing'), findsOneWidget);
  });
}
