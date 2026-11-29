// Golden (pixel) tests for the Journal v2 UI.
//
// These render the v2 widgets with the real app fonts and compare against
// the checked-in goldens under test/goldens/. Run `rflutter test` to verify;
// `rflutter test --update-goldens` to regenerate after an intentional change.
//
// The goldens are generated on the Linux test host; keep them in step with
// the Flutter version the host runs.

import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/journal/domain/journal_day.dart';
import 'package:anchor/features/journal/domain/journal_meta.dart';
import 'package:anchor/features/journal/presentation/journal_providers.dart';
import 'package:anchor/features/journal/presentation/widgets/journal_cards_list.dart';
import 'package:anchor/features/journal/presentation/widgets/journal_day_cards.dart';
import 'package:anchor/features/journal/presentation/widgets/journal_stats_row.dart';
import 'package:anchor/features/notes/domain/note.dart';
import 'package:anchor/features/tags/domain/tag.dart';
import 'package:anchor/features/tags/presentation/tags_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the app's bundled fonts so goldens render the real type, not Ahem.
Future<void> _loadAppFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      final data = await rootBundle.load(path);
      loader.addFont(Future.value(data));
    }
    await loader.load();
  }

  await load('DM Sans', ['assets/fonts/DMSans-Variable.ttf']);
  await load('Manrope', ['assets/fonts/Manrope-Variable.ttf']);
  await load('Playfair Display', ['assets/fonts/PlayfairDisplay-Bold.ttf']);
  await load('Literata', [
    'assets/fonts/Literata-Regular.ttf',
    'assets/fonts/Literata-Bold.ttf',
  ]);
  await load('JetBrains Mono', [
    'assets/fonts/JetBrainsMono-Regular.ttf',
    'assets/fonts/JetBrainsMono-Bold.ttf',
  ]);
}

class _Tags extends TagsController {
  _Tags(this.tags);
  final List<Tag> tags;
  @override
  Stream<List<Tag>> build() => Stream.value(tags);
}

const _journalTag = Tag(id: 'journal', name: 'journal');
const _travelTag = Tag(id: 't1', name: 'travel');
final _tags = [_journalTag, _travelTag];

/// Pumps [sliver] in a phone-sized scroll view, light or dark.
Future<void> _pumpPhone(
  WidgetTester tester,
  Widget sliver, {
  bool dark = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tagsControllerProvider.overrideWith(() => _Tags(_tags)),
        journalTagProvider.overrideWithValue(_journalTag),
      ],
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        home: Scaffold(body: CustomScrollView(slivers: [sliver])),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A journal entry with an optional mood, tag list and time.
JournalDayEntry _entry({
  JournalMood? mood,
  List<String> tagIds = const [],
  DateTime? at,
}) {
  final time = at ?? DateTime(2026, 11, 17, 9, 41);
  final content = composeJournalContent(
    JournalMeta(mood: mood, entryAt: time),
    'body line',
  )!;
  return JournalDayEntry(
    note: Note(
      id: 'n1',
      title: 'Morning pages',
      content: content,
      tagIds: tagIds,
    ),
    meta: JournalMeta(mood: mood, entryAt: time),
  );
}

void main() {
  setUpAll(_loadAppFonts);

  testWidgets('journal day cards: mood chip + tag', (tester) async {
    await _pumpPhone(
      tester,
      JournalDayCards(
        days: [
          JournalDay(
            day: DateTime(2026, 11, 17),
            entries: [
              _entry(mood: JournalMood.calm, tagIds: ['journal', 't1']),
            ],
          ),
        ],
        journalTagId: 'journal',
        onOpen: (_) {},
      ),
    );
    await expectLater(
      find.byType(JournalDayCards),
      matchesGoldenFile('goldens/journal_day_cards.png'),
    );
  });

  testWidgets('journal cards list', (tester) async {
    await _pumpPhone(
      tester,
      JournalCardsList(
        days: [
          JournalDay(
            day: DateTime(2026, 11, 19),
            // Newest first, as groupJournalDays stores the day's entries.
            entries: [
              JournalDayEntry(
                note: Note(
                  id: 'n2',
                  title: '',
                  content: composeJournalContent(
                    JournalMeta(entryAt: DateTime(2026, 11, 19, 20, 15)),
                    'Slow start. Coffee, toast, and the radio next door.',
                  ),
                ),
                meta: JournalMeta(entryAt: DateTime(2026, 11, 19, 20, 15)),
              ),
              _entry(
                mood: JournalMood.calm,
                tagIds: ['journal', 't1'],
                at: DateTime(2026, 11, 19, 8, 12),
              ),
            ],
          ),
        ],
        journalTagId: 'journal',
        onOpen: (_) {},
      ),
    );
    await expectLater(
      find.byType(JournalCardsList),
      matchesGoldenFile('goldens/journal_cards_list.png'),
    );
  });

  testWidgets('journal stats row: streak + on-this-day + throwback', (
    tester,
  ) async {
    // Pinned: the streak badge, the throwback line and the today line all
    // follow the clock, so an unpinned day changes this image every day and
    // the golden fails on its own.
    final today = DateTime(2026, 11, 25);
    await _pumpPhone(
      tester,
      SliverToBoxAdapter(
        child: JournalStatsRow(
          now: today,
          days: [
            JournalDay(day: today, entries: [_entry()]),
            JournalDay(
              day: DateTime(today.year, today.month, today.day - 1),
              entries: [_entry()],
            ),
            JournalDay(
              day: DateTime(today.year, today.month, today.day - 2),
              entries: [_entry()],
            ),
            JournalDay(
              day: DateTime(today.year - 1, today.month, today.day),
              entries: [_entry()],
            ),
          ],
        ),
      ),
    );
    await expectLater(
      find.byType(JournalStatsRow),
      matchesGoldenFile('goldens/journal_stats_row.png'),
    );
  });

  testWidgets('journal day cards (dark): mood chip + tag', (tester) async {
    await _pumpPhone(
      tester,
      JournalDayCards(
        days: [
          JournalDay(
            day: DateTime(2026, 11, 17),
            entries: [
              _entry(mood: JournalMood.calm, tagIds: ['journal', 't1']),
            ],
          ),
        ],
        journalTagId: 'journal',
        onOpen: (_) {},
      ),
      dark: true,
    );
    await expectLater(
      find.byType(JournalDayCards),
      matchesGoldenFile('goldens/journal_day_cards_dark.png'),
    );
  });

  testWidgets('journal cards list (dark)', (tester) async {
    await _pumpPhone(
      tester,
      JournalCardsList(
        days: [
          JournalDay(
            day: DateTime(2026, 11, 19),
            // Newest first, as groupJournalDays stores the day's entries.
            entries: [
              JournalDayEntry(
                note: Note(
                  id: 'n2',
                  title: '',
                  content: composeJournalContent(
                    JournalMeta(entryAt: DateTime(2026, 11, 19, 20, 15)),
                    'Slow start. Coffee, toast, and the radio next door.',
                  ),
                ),
                meta: JournalMeta(entryAt: DateTime(2026, 11, 19, 20, 15)),
              ),
              _entry(
                mood: JournalMood.calm,
                tagIds: ['journal', 't1'],
                at: DateTime(2026, 11, 19, 8, 12),
              ),
            ],
          ),
        ],
        journalTagId: 'journal',
        onOpen: (_) {},
      ),
      dark: true,
    );
    await expectLater(
      find.byType(JournalCardsList),
      matchesGoldenFile('goldens/journal_cards_list_dark.png'),
    );
  });

  testWidgets('journal stats row (dark)', (tester) async {
    // Pinned: the streak badge, the throwback line and the today line all
    // follow the clock, so an unpinned day changes this image every day and
    // the golden fails on its own.
    final today = DateTime(2026, 11, 25);
    await _pumpPhone(
      tester,
      SliverToBoxAdapter(
        child: JournalStatsRow(
          now: today,
          days: [
            JournalDay(day: today, entries: [_entry()]),
            JournalDay(
              day: DateTime(today.year, today.month, today.day - 1),
              entries: [_entry()],
            ),
            JournalDay(
              day: DateTime(today.year, today.month, today.day - 2),
              entries: [_entry()],
            ),
            JournalDay(
              day: DateTime(today.year - 1, today.month, today.day),
              entries: [_entry()],
            ),
          ],
        ),
      ),
      dark: true,
    );
    await expectLater(
      find.byType(JournalStatsRow),
      matchesGoldenFile('goldens/journal_stats_row_dark.png'),
    );
  });
}
