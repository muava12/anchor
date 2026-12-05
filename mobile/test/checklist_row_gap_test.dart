import 'dart:convert';

import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/core/theme/display_density.dart';
import 'package:anchor/core/theme/note_typography.dart';
import 'package:anchor/core/theme/tokens/anchor_tokens.dart';
import 'package:anchor/features/notes/presentation/editor/editor_palette.dart';
import 'package:anchor/features/notes/presentation/editor/list_markers.dart';
import 'package:anchor/features/notes/presentation/editor/rich_text_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';

final _plain = AnchorColors.light.notes['none']!;

final _palette = EditorPalette(
  muted: _plain.muted,
  surface: _plain.surface,
  border: _plain.border,
  background: _plain.bg,
  highlightFill: (name) => AnchorColors.light.highlights[name]!.fill,
  highlightInk: (name) => AnchorColors.light.highlights[name]!.ink!,
);

Map<String, Object> _line(String text, Map<String, Object> attributes) => {
  'insert': text,
  'attributes': attributes,
};

final _note = jsonEncode({
  'ops': [
    {'insert': 'Shopping\n'},
    {'insert': 'milk'},
    _line('\n', {'list': 'unchecked'}),
    {'insert': 'eggs'},
    _line('\n', {'list': 'unchecked'}),
    {'insert': 'tea'},
    _line('\n', {'list': 'unchecked'}),
    {'insert': 'a note after the list'},
    _line('\n', {'list': 'unchecked'}),
  ],
});

void main() {
  Future<void> pumpNote(
    WidgetTester tester, {
    required DisplayDensity density,
    required double textSize,
  }) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(density, NoteFont.sans, textSize),
        localizationsDelegates:
            FlutterQuillLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: RichTextEditor(
              initialContent: _note,
              focusNode: focus,
              canEdit: true,
              scrollController: scroll,
              palette: _palette,
              sortChecklistItems: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  List<Rect> boxes(WidgetTester tester) => [
    for (final element in find.byType(NoteCheckBox).evaluate())
      tester.getRect(find.byWidget(element.widget)),
  ];

  void expectGaps(List<Rect> rows, double least) {
    expect(rows.length, greaterThan(1));
    for (var i = 0; i < rows.length - 1; i++) {
      expect(
        rows[i + 1].top - rows[i].bottom,
        greaterThanOrEqualTo(least - 0.01),
        reason: 'row ${i + 1} sits on row $i',
      );
    }
  }

  testWidgets('the smallest note text keeps a gap between checklist rows', (
    tester,
  ) async {
    await pumpNote(
      tester,
      density: DisplayDensity.compact,
      textSize: NoteTextSize.min,
    );
    expectGaps(boxes(tester), AnchorTokens.spaceXxs);
  });

  testWidgets('the smallest note text keeps a gap at the standard density', (
    tester,
  ) async {
    await pumpNote(
      tester,
      density: DisplayDensity.standard,
      textSize: NoteTextSize.min,
    );
    expectGaps(boxes(tester), AnchorTokens.spaceXxs);
  });

  testWidgets('the standard note text keeps a gap between checklist rows', (
    tester,
  ) async {
    await pumpNote(
      tester,
      density: DisplayDensity.compact,
      textSize: NoteTextSize.standard,
    );
    expectGaps(boxes(tester), AnchorTokens.spaceXxs);
  });
}
