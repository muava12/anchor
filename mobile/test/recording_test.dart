// The recorder's Dart side: what the service reports, and how the app reads
// it back. The microphone itself is Android's; these tests cover the seam.

import 'package:anchor/features/recording/data/recorder_channel.dart';
import 'package:anchor/features/recording/domain/recording.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ActiveRecording', () {
    test('elapsed time leaves out the paused stretch', () {
      final started = DateTime(2026, 12, 1, 10);
      final recording = ActiveRecording(
        noteId: 'n1',
        title: 'Groceries',
        path: '/tmp/recording_1.m4a',
        startedAt: started,
        pausedTotal: const Duration(seconds: 30),
      );

      expect(
        recording.elapsedAt(started.add(const Duration(minutes: 2))),
        const Duration(seconds: 90),
      );
    });

    test('elapsed time stops while it is paused', () {
      final started = DateTime(2026, 12, 1, 10);
      final pausedAt = started.add(const Duration(seconds: 20));
      final recording = ActiveRecording(
        noteId: 'n1',
        title: '',
        path: '/tmp/recording_1.m4a',
        startedAt: started,
        pausedSince: pausedAt,
      );

      expect(recording.paused, isTrue);
      final at = pausedAt.add(const Duration(minutes: 5));
      expect(recording.elapsedAt(at), const Duration(seconds: 20));
    });

    test('reads the service map, levels and all', () {
      final recording = ActiveRecording.fromMap({
        'noteId': 'n1',
        'title': 'Groceries',
        'path': '/tmp/recording_1.m4a',
        'startedAtMillis': 1795000000000,
        'pausedTotalMillis': 1500,
        'pausedSinceMillis': null,
        'levels': [0, 0.5, 1.4],
      });

      expect(recording, isNotNull);
      expect(recording!.noteId, 'n1');
      expect(recording.title, 'Groceries');
      expect(recording.paused, isFalse);
      expect(recording.pausedTotal, const Duration(milliseconds: 1500));
      expect(recording.levels, [0.0, 0.5, 1.0]);
      expect(recording.belongsTo('n1'), isTrue);
      expect(recording.belongsTo('n2'), isFalse);
      expect(recording.belongsTo(null), isFalse);
    });

    test('a map without a note or a path is not a recording', () {
      expect(ActiveRecording.fromMap(null), isNull);
      expect(ActiveRecording.fromMap({'noteId': 'n1'}), isNull);
      expect(FinishedRecording.fromMap('nonsense'), isNull);
    });
  });

  group('RecorderChannel', () {
    const channel = RecorderChannel();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      messenger.setMockMethodCallHandler(
        const MethodChannel(RecorderChannel.channelName),
        (call) async {
          calls.add(call);
          return switch (call.method) {
            'state' => {
              'noteId': 'n1',
              'title': 'Groceries',
              'path': '/tmp/recording_1.m4a',
              'startedAtMillis': 1795000000000,
              'pausedTotalMillis': 0,
              'pausedSinceMillis': null,
              'levels': const <double>[0.2],
            },
            'drainFinished' => {
              'noteId': 'n1',
              'path': '/tmp/recording_1.m4a',
              'durationMillis': 4200,
            },
            _ => true,
          };
        },
      );
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel(RecorderChannel.channelName),
        null,
      );
    });

    test(
      'start carries the note, the title and the words for the card',
      () async {
        await channel.start(
          noteId: 'n1',
          title: 'Groceries',
          labels: const {'stop': 'Stop'},
        );

        expect(calls.single.method, 'start');
        expect(calls.single.arguments, {
          'noteId': 'n1',
          'title': 'Groceries',
          'labels': {'stop': 'Stop'},
        });
      },
    );

    test('state comes back as the recording that runs', () async {
      final recording = await channel.state();

      expect(recording, isNotNull);
      expect(recording!.noteId, 'n1');
      expect(recording.levels, [0.2]);
    });

    test('a finished recording is read with its length', () async {
      final finished = await channel.drainFinished();

      expect(finished, isNotNull);
      expect(finished!.path, '/tmp/recording_1.m4a');
      expect(finished.duration, const Duration(milliseconds: 4200));
    });

    test('pause, resume and stop each reach the service', () async {
      await channel.pause();
      await channel.resume();
      await channel.stop();

      expect(calls.map((call) => call.method), ['pause', 'resume', 'stop']);
    });
  });
}
