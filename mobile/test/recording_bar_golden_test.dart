// Golden (pixel) tests for the recording bar.
//
// Renders the bar from the recorder design in its two shapes and in both
// themes, with the app fonts, against the checked-in goldens under
// test/goldens/. `rflutter test --update-goldens` regenerates them.

import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/notes/presentation/widgets/recording_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the app's bundled fonts so goldens render the real type, not Ahem.
Future<void> _loadAppFonts() async {
  final loader = FontLoader('DM Sans');
  loader.addFont(
    Future.value(rootBundle.load('assets/fonts/DMSans-Variable.ttf')),
  );
  await loader.load();
}

/// Levels that draw the meter as the design draws it, so the picture is not a
/// flat line: heights taken from the design, over the meter's 6..25 px track.
List<double> _levels() => [
  for (final height in [
    6.0,
    21.0,
    21.0,
    10.0,
    8.0,
    9.0,
    14.0,
    6.0,
    21.0,
    25.0,
    14.0,
    13.0,
    16.0,
    8.0,
    6.0,
    14.0,
    21.0,
    13.0,
    15.0,
    24.0,
    17.0,
    6.0,
  ])
    (height - 6) / 19,
];

Future<void> _pumpBar(
  WidgetTester tester, {
  required bool dark,
  required bool compact,
  bool paused = false,
}) async {
  tester.view.physicalSize = const Size(390, 140);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      home: Scaffold(
        body: Center(
          child: RecordingBar(
            elapsed: const Duration(minutes: 4, seconds: 12),
            levels: _levels(),
            paused: paused,
            compact: compact,
            onPauseResume: () {},
            onStop: () {},
          ),
        ),
      ),
    ),
  );
  // The dot beats forever, so settle by pumping a fixed part of the pulse.
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  setUpAll(_loadAppFonts);

  testWidgets('recording bar: tall, light', (tester) async {
    await _pumpBar(tester, dark: false, compact: false);
    await expectLater(
      find.byType(RecordingBar),
      matchesGoldenFile('goldens/recording_bar_light.png'),
    );
  });

  testWidgets('recording bar: tall, dark', (tester) async {
    await _pumpBar(tester, dark: true, compact: false);
    await expectLater(
      find.byType(RecordingBar),
      matchesGoldenFile('goldens/recording_bar_dark.png'),
    );
  });

  testWidgets('recording bar: short with keyboard open, light', (tester) async {
    await _pumpBar(tester, dark: false, compact: true);
    await expectLater(
      find.byType(RecordingBar),
      matchesGoldenFile('goldens/recording_bar_compact_light.png'),
    );
  });

  testWidgets('recording bar: short with keyboard open, dark', (tester) async {
    await _pumpBar(tester, dark: true, compact: true);
    await expectLater(
      find.byType(RecordingBar),
      matchesGoldenFile('goldens/recording_bar_compact_dark.png'),
    );
  });

  testWidgets('recording bar: paused, light', (tester) async {
    await _pumpBar(tester, dark: false, compact: false, paused: true);
    await expectLater(
      find.byType(RecordingBar),
      matchesGoldenFile('goldens/recording_bar_paused_light.png'),
    );
  });
}
