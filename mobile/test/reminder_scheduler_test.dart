import 'dart:async';

import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/core/session/active_user_id_provider.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/features/auth/domain/user.dart';
import 'package:anchor/features/auth/presentation/auth_controller.dart';
import 'package:anchor/features/notes/data/repository/notes_repository.dart';
import 'package:anchor/features/notes/domain/note.dart';
import 'package:anchor/features/reminders/data/notification_gateway.dart';
import 'package:anchor/features/reminders/data/reminder_actions.dart';
import 'package:anchor/features/reminders/data/reminder_scheduler.dart';
import 'package:anchor/features/reminders/domain/reminder_schedule.dart';
import 'package:anchor/features/reminders/domain/snoozed_occurrences.dart';
import 'package:anchor/features/tags/data/repository/tags_repository.dart';
import 'package:anchor/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class RecordingGateway implements NotificationGateway {
  RecordingGateway({
    this.failsOnId,
    this.failsOnce = false,
    this.pending = const [],
    this.hold,
    this.throwsOnCancelAll = false,
  });

  final int? failsOnId;

  final bool failsOnce;
  final List<int> pending;

  /// Holds the first pass inside [pendingIds] until it is completed.
  final Completer<void>? hold;

  final bool throwsOnCancelAll;

  /// Per-id scheduled-time override for [pendingTimes]; null = unknown.
  DateTime? Function(int id)? pendingTimesOverride;

  /// Holds every card the gateway was asked to show, in order.
  final rings = <ScheduledNotification>[];
  final scheduled = <int>[];
  final cancelled = <int>[];
  int cancelAllCalls = 0;

  int passes = 0;
  int _refusals = 0;

  @override
  Future<void> schedule(ScheduledNotification notification) async {
    if (notification.id == failsOnId && (!failsOnce || _refusals == 0)) {
      _refusals++;
      throw Exception('the OS refused notification ${notification.id}');
    }
    rings.add(notification);
    scheduled.add(notification.id);
  }

  @override
  Future<void> cancel(int id) async => cancelled.add(id);

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    if (throwsOnCancelAll) throw Exception('the OS refused to clear');
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<List<int>> pendingIds() async {
    passes++;
    final waiting = hold;
    if (waiting != null && !waiting.isCompleted) await waiting.future;
    return pending;
  }

  @override
  Future<Map<int, DateTime?>> pendingTimes() async {
    passes++;
    final waiting = hold;
    if (waiting != null && !waiting.isCompleted) await waiting.future;
    // Default: a stale time (10 min ago) so orphans are cancelled, matching
    // the pre-grace-period behaviour. Tests that exercise the grace period
    // override with a recent time via [pendingTimesOverride].
    final override = pendingTimesOverride;
    final stale = DateTime.now().subtract(const Duration(minutes: 10));
    return {for (final id in pending) id: override?.call(id) ?? stale};
  }

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  bool get requiresExactAlarmPermission => false;

  @override
  Future<bool> canScheduleExact() async => true;

  @override
  Future<void> requestExactPermission() async {}

  @override
  Future<bool> requestFullScreenIntentPermission() async => true;

  @override
  Future<bool> canDrawOverlays() async => true;

  @override
  Future<void> requestOverlayPermission() async {}

  @override
  Future<bool> canUseFullScreenIntent() async => true;

  @override
  Future<int> androidSdkInt() async => 0;
}

class StubAuthController extends AuthController {
  @override
  Future<User?> build() async =>
      const User(id: 'user-1', email: 'me@example.com', name: 'Me');
}

class StubNotesRepository implements NotesRepository {
  StubNotesRepository(this._notes, {Note? note}) : _note = note;

  final Stream<List<Note>> _notes;
  final Note? _note;

  /// Every reminder the repository was asked to write, in order.
  final remindersSet = <NoteReminder?>[];

  @override
  Stream<List<Note>> watchNotes({String? tagId}) => _notes;

  @override
  Future<Note?> getNote(String id) async => _note?.id == id ? _note : null;

  @override
  Future<void> setReminder(String noteId, NoteReminder? reminder) async {
    remindersSet.add(reminder);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class StubPreferences extends PreferencesRepository {
  StubPreferences() : super(const FlutterSecureStorage());

  SnoozedOccurrences snoozed = const SnoozedOccurrences.empty();

  @override
  Future<SnoozedOccurrences> getSnoozedOccurrences() async => snoozed;

  @override
  Future<void> setSnoozedOccurrences(SnoozedOccurrences value) async {
    snoozed = value;
  }
}

final _english = lookupAppLocalizations(const Locale('en'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 9, 4, 12);

  Note note({
    required String id,
    required int slot,
    String? remindAt,
    ReminderRecurrence recurrence = ReminderRecurrence.none,
    NoteState state = NoteState.active,
    bool isArchived = false,
    String title = 'Groceries',
    String? content,
  }) => Note(
    id: id,
    title: title,
    content: content,
    state: state,
    isArchived: isArchived,
    reminderSlot: slot,
    reminder: remindAt == null
        ? null
        : NoteReminder(remindAt: remindAt, recurrence: recurrence),
  );

  test('schedules a future reminder against its slot', () {
    final desired = desiredReminders(
      [note(id: 'n1', slot: 7, remindAt: '2026-09-04T18:00')],
      now: now,
      l10n: _english,
    );

    expect(desired, hasLength(1));
    expect(desired.single.id, 7);
    expect(desired.single.at, DateTime(2026, 9, 4, 18));
    expect(desired.single.noteId, 'n1');
    expect(desired.single.title, 'Groceries');
  });

  test('heads a note with no title with its first line of text', () {
    final desired = desiredReminders(
      [
        note(
          id: 'n1',
          slot: 1,
          remindAt: '2026-09-04T18:00',
          title: '  ',
          content: '{"ops":[{"insert":"\\nBuy milk\\nand eggs\\n"}]}',
        ),
      ],
      now: now,
      l10n: _english,
    );

    expect(desired.single.title, 'Buy milk');
    expect(desired.single.body, 'and eggs');
  });

  test("puts a titled note's first line of text under the title", () {
    final desired = desiredReminders(
      [
        note(
          id: 'n1',
          slot: 1,
          remindAt: '2026-09-04T18:00',
          content: '{"ops":[{"insert":"\\nBuy milk\\nand eggs\\n"}]}',
        ),
      ],
      now: now,
      l10n: _english,
    );

    expect(desired.single.title, 'Groceries');
    expect(desired.single.body, 'Buy milk');
  });

  test('leaves the body empty when the heading is the only line', () {
    final desired = desiredReminders(
      [
        note(
          id: 'n1',
          slot: 1,
          remindAt: '2026-09-04T18:00',
          title: '',
          content: '{"ops":[{"insert":"Buy milk\\n"}]}',
        ),
      ],
      now: now,
      l10n: _english,
    );

    expect(desired.single.title, 'Buy milk');
    expect(desired.single.body, isEmpty);
  });

  test('heads a note with no title or text with just "Reminder"', () {
    final desired = desiredReminders(
      [note(id: 'n1', slot: 1, remindAt: '2026-09-04T18:00', title: '')],
      now: now,
      l10n: _english,
    );

    expect(desired.single.title, 'Reminder');
    expect(desired.single.body, isEmpty);
  });

  test('drops a note with no reminder', () {
    expect(
      desiredReminders(
        [note(id: 'n1', slot: 1)],
        now: now,
        l10n: _english,
      ),
      isEmpty,
    );
  });

  test('drops a one-off whose time has passed', () {
    final desired = desiredReminders(
      [note(id: 'n1', slot: 1, remindAt: '2026-09-04T09:00')],
      now: now,
      l10n: _english,
    );
    expect(desired, isEmpty);
  });

  test('keeps a repeating reminder anchored in the past', () {
    final desired = desiredReminders(
      [
        note(
          id: 'n1',
          slot: 1,
          remindAt: '2026-09-01T09:00',
          recurrence: ReminderRecurrence.daily,
        ),
      ],
      now: now,
      l10n: _english,
    );
    expect(desired.single.at, DateTime(2026, 9, 5, 9));
    expect(desired.single.repeat, DateTimeComponents.time);
  });

  group('a repeating reminder with a live snooze', () {
    test('rings the snoozed time once, not its original period', () {
      final desired = desiredReminders(
        [
          note(
            id: 'n1',
            slot: 7,
            remindAt: '2026-09-04T18:00',
            recurrence: ReminderRecurrence.daily,
          ),
        ],
        now: now,
        l10n: _english,
        snoozed: const SnoozedOccurrences({'n1': '2026-09-04T18:30'}),
      );

      expect(desired, hasLength(1));
      expect(desired.single.id, 7);
      expect(desired.single.at, DateTime(2026, 9, 4, 18, 30));
      expect(desired.single.repeat, isNull);
    });

    test('a snooze whose time has passed falls back to the period', () {
      final desired = desiredReminders(
        [
          note(
            id: 'n1',
            slot: 7,
            remindAt: '2026-09-04T18:00',
            recurrence: ReminderRecurrence.daily,
          ),
        ],
        now: now,
        l10n: _english,
        snoozed: const SnoozedOccurrences({'n1': '2026-09-04T09:00'}),
      );

      expect(desired.single.at, DateTime(2026, 9, 4, 18));
      expect(desired.single.repeat, DateTimeComponents.time);
    });

    test('a one-off snooze is unaffected by the snooze map', () {
      final desired = desiredReminders(
        [note(id: 'n1', slot: 7, remindAt: '2026-09-04T18:00')],
        now: now,
        l10n: _english,
        snoozed: const SnoozedOccurrences({'n1': '2026-09-04T18:30'}),
      );

      expect(desired.single.at, DateTime(2026, 9, 4, 18));
      expect(desired.single.repeat, isNull);
    });
  });

  test('drops trashed and archived notes', () {
    final desired = desiredReminders(
      [
        note(
          id: 'n1',
          slot: 1,
          remindAt: '2026-09-04T18:00',
          state: NoteState.trashed,
        ),
        note(id: 'n2', slot: 2, remindAt: '2026-09-04T18:00', isArchived: true),
      ],
      now: now,
      l10n: _english,
    );
    expect(desired, isEmpty);
  });

  test('skips a reminder that has no slot yet', () {
    final orphan = Note(
      id: 'n1',
      title: 'no slot',
      reminder: const NoteReminder(remindAt: '2026-09-04T18:00'),
    );
    expect(desiredReminders([orphan], now: now, l10n: _english), isEmpty);
  });

  test('orders soonest first', () {
    final desired = desiredReminders(
      [
        note(id: 'late', slot: 1, remindAt: '2026-09-06T09:00'),
        note(id: 'soon', slot: 2, remindAt: '2026-09-04T18:00'),
        note(id: 'mid', slot: 3, remindAt: '2026-09-05T09:00'),
      ],
      now: now,
      l10n: _english,
    );

    expect(desired.map((item) => item.noteId), ['soon', 'mid', 'late']);
  });

  test('caps at the soonest maxScheduledReminders', () {
    final notes = [
      for (var i = 0; i < maxScheduledReminders + 20; i++)
        note(id: 'n$i', slot: i + 1, remindAt: '2026-09-04T18:00'),
    ];

    expect(
      desiredReminders(notes, now: now, l10n: _english),
      hasLength(maxScheduledReminders),
    );
  });

  test('maps every recurrence onto an OS repeat', () {
    expect(matchComponentsFor(ReminderRecurrence.none), isNull);
    expect(
      matchComponentsFor(ReminderRecurrence.daily),
      DateTimeComponents.time,
    );
    expect(
      matchComponentsFor(ReminderRecurrence.weekly),
      DateTimeComponents.dayOfWeekAndTime,
    );
    expect(
      matchComponentsFor(ReminderRecurrence.monthly),
      DateTimeComponents.dayOfMonthAndTime,
    );
    expect(
      matchComponentsFor(ReminderRecurrence.yearly),
      DateTimeComponents.dateAndTime,
    );
  });

  group('a repeat the OS would ring on the wrong date', () {
    Note monthlyFromMarch() => note(
      id: 'n1',
      slot: 7,
      remindAt: '2027-03-01T09:00',
      recurrence: ReminderRecurrence.monthly,
    );

    test('rings from its first date on dated one-time notifications', () {
      final desired = desiredReminders(
        [monthlyFromMarch()],
        now: now,
        l10n: _english,
      );

      expect(desired.map((item) => item.at), [
        for (var month = 0; month < 12; month++)
          DateTime(2027, 3 + month, 1, 9),
      ]);
      expect(desired.every((item) => item.repeat == null), isTrue);
      expect(desired.every((item) => item.noteId == 'n1'), isTrue);
      expect(desired.every((item) => item.title == 'Groceries'), isTrue);
    });

    test('keeps one id per ring, starting from the slot', () {
      final desired = desiredReminders(
        [monthlyFromMarch()],
        now: now,
        l10n: _english,
      );

      expect(desired.first.id, 7);
      expect(desired.map((item) => item.id).toSet(), hasLength(12));
    });

    test('moves to the OS repeat once its first date is the next match', () {
      final desired = desiredReminders(
        [monthlyFromMarch()],
        now: DateTime(2027, 2, 10),
        l10n: _english,
      );

      expect(desired.single.id, 7);
      expect(desired.single.at, DateTime(2027, 3, 1, 9));
      expect(desired.single.repeat, DateTimeComponents.dayOfMonthAndTime);
    });

    test('stays on the OS repeat after its first date', () {
      final desired = desiredReminders(
        [monthlyFromMarch()],
        now: DateTime(2027, 3, 2),
        l10n: _english,
      );

      expect(desired.single.id, 7);
      expect(desired.single.at, DateTime(2027, 4, 1, 9));
      expect(desired.single.repeat, DateTimeComponents.dayOfMonthAndTime);
    });

    test('moving to the OS repeat cancels the other dated rings', () async {
      final dated = desiredReminders(
        [monthlyFromMarch()],
        now: now,
        l10n: _english,
      );
      final repeating = desiredReminders(
        [monthlyFromMarch()],
        now: DateTime(2027, 2, 10),
        l10n: _english,
      );
      final gateway = RecordingGateway();

      await applyReminders(
        gateway,
        repeating,
        pending: {
          for (final item in dated)
            item.id: DateTime.now().subtract(const Duration(minutes: 10)),
        },
      );

      expect(gateway.scheduled, [7]);
      expect(gateway.cancelled.toSet(), {
        for (final item in dated.skip(1)) item.id,
      });
    });

    test('a month-end day stays on dated rings through short months', () {
      final desired = desiredReminders(
        [
          note(
            id: 'n1',
            slot: 7,
            remindAt: '2026-01-31T09:00',
            recurrence: ReminderRecurrence.monthly,
          ),
        ],
        now: now,
        l10n: _english,
      );

      expect(desired, hasLength(12));
      expect(desired.every((item) => item.repeat == null), isTrue);
      expect(desired.take(3).map((item) => item.at), [
        DateTime(2026, 9, 30, 9),
        DateTime(2026, 10, 31, 9),
        DateTime(2026, 11, 30, 9),
      ]);
    });

    test('a repeat that starts tomorrow stays quiet today', () {
      final desired = desiredReminders(
        [
          note(
            id: 'n1',
            slot: 7,
            remindAt: '2026-09-05T18:00',
            recurrence: ReminderRecurrence.daily,
          ),
        ],
        now: now,
        l10n: _english,
      );

      expect(desired.first.at, DateTime(2026, 9, 5, 18));
      expect(desired.every((item) => item.repeat == null), isTrue);
    });

    test('a repeat the OS gets right keeps a single notification', () {
      final desired = desiredReminders(
        [
          note(
            id: 'n1',
            slot: 7,
            remindAt: '2026-09-05T09:00',
            recurrence: ReminderRecurrence.daily,
          ),
        ],
        now: now,
        l10n: _english,
      );

      expect(desired.single.at, DateTime(2026, 9, 5, 9));
      expect(desired.single.repeat, DateTimeComponents.time);
    });

    test('the cap keeps the soonest rings of every note', () {
      final notes = [
        for (var i = 0; i < 6; i++)
          note(
            id: 'n$i',
            slot: i + 1,
            remindAt: '2027-03-01T09:00',
            recurrence: ReminderRecurrence.monthly,
          ),
        note(id: 'soon', slot: 9, remindAt: '2027-03-02T09:00'),
      ];

      final desired = desiredReminders(notes, now: now, l10n: _english);

      expect(desired, hasLength(maxScheduledReminders));
      expect(desired.first.at, DateTime(2027, 3, 1, 9));
      expect(desired.any((item) => item.noteId == 'soon'), isTrue);
    });
  });

  group('applyReminders', () {
    final soon = DateTime(2026, 9, 4, 18);

    DesiredReminder desired(int id) => DesiredReminder(
      id: id,
      at: soon,
      title: 'Groceries',
      repeat: null,
      noteId: 'n$id',
    );

    test('schedules every reminder and cancels the orphans', () async {
      final gateway = RecordingGateway();

      final stale = DateTime.now().subtract(const Duration(minutes: 10));
      final report = await applyReminders(
        gateway,
        [desired(1), desired(2)],
        pending: {2: stale, 9: stale},
      );

      expect(gateway.scheduled, [1, 2]);
      expect(gateway.cancelled, [9]);
      expect(report.cancelled, 1);
      expect(report.failed, 0);
    });

    test('a freshly fired card is kept on the OS for the heads-up', () async {
      final gateway = RecordingGateway();

      final fresh = DateTime.now().subtract(const Duration(seconds: 30));
      final stale = DateTime.now().subtract(const Duration(minutes: 10));
      final report = await applyReminders(
        gateway,
        [desired(1), desired(2)],
        // 2 is wanted (not an orphan); 9 is stale (cancel); 10 is fresh (keep).
        pending: {2: stale, 9: stale, 10: fresh},
      );

      expect(gateway.scheduled, [1, 2]);
      // 9 is a stale orphan: cancelled. 10 is a fresh orphan: kept.
      expect(gateway.cancelled, [9]);
      expect(report.cancelled, 1);
    });

    test('unknown scheduled time is kept (previous app instance)', () async {
      final gateway = RecordingGateway();

      final report = await applyReminders(
        gateway,
        [desired(1)],
        pending: {1: null, 9: null},
      );

      // Both unknown: kept on the OS.
      expect(gateway.cancelled, isEmpty);
      expect(report.cancelled, 0);
    });

    test('one reminder the OS refuses does not stop the rest', () async {
      final gateway = RecordingGateway(failsOnId: 2);

      final report = await applyReminders(gateway, [
        desired(1),
        desired(2),
        desired(3),
      ], pending: const {});

      expect(gateway.scheduled, [1, 3]);
      expect(report.failed, 1);
    });
  });

  group('ReminderScheduler', () {
    /// Long enough for the notes watch to settle and one pass to run.
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 1500));

    Future<ProviderContainer> start(
      RecordingGateway gateway,
      Stream<List<Note>> notes, {
      String? userId = 'user-1',
      PreferencesRepository? preferences,
      Note? note,
    }) async {
      final container = ProviderContainer(
        overrides: [
          appBootstrapProvider.overrideWithValue(AppBootstrap(userId: userId)),
          notificationGatewayProvider.overrideWithValue(gateway),
          notesRepositoryProvider.overrideWithValue(
            StubNotesRepository(notes, note: note),
          ),
          tagsRepositoryProvider.overrideWithValue(TagsRepository.empty()),
          authControllerProvider.overrideWith(StubAuthController.new),
          preferencesRepositoryProvider.overrideWithValue(
            preferences ?? StubPreferences(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.future);
      // Riverpod pauses a provider nobody listens to.
      container.listen(reminderSchedulerProvider, (_, _) {});
      return container;
    }

    // A date still to come, so a launch keeps the card.
    final ahead = DateTime.now().add(const Duration(days: 1));
    final aheadDate =
        '${ahead.year}-${ahead.month.toString().padLeft(2, '0')}-'
        '${ahead.day.toString().padLeft(2, '0')}';

    Note pending(String id, int slot) =>
        note(id: id, slot: slot, remindAt: '${aheadDate}T09:00');

    test('a launch leaves the notifications on screen alone', () async {
      final gateway = RecordingGateway();

      await start(gateway, Stream.value([pending('n1', 1)]));
      await settle();

      expect(gateway.cancelAllCalls, 0);
      expect(gateway.scheduled, [1]);
    });

    test('a repeat that starts later reaches the OS as dated rings', () async {
      final gateway = RecordingGateway();

      await start(
        gateway,
        Stream.value([
          note(
            id: 'n1',
            slot: 1,
            remindAt: '2099-03-01T09:00',
            recurrence: ReminderRecurrence.monthly,
          ),
        ]),
      );
      await settle();

      expect(gateway.scheduled, hasLength(12));
    });

    test('signing out clears everything the OS holds', () async {
      final gateway = RecordingGateway();

      await start(gateway, const Stream.empty(), userId: null);
      await settle();

      expect(gateway.cancelAllCalls, 1);
    });

    test('a live snooze holds the card at its snoozed time', () async {
      final gateway = RecordingGateway();
      // Daily 18:00; now is 12:00, so the snooze at 18:30 is still ahead.
      final snoozed = StubPreferences()
        ..snoozed = const SnoozedOccurrences({'n1': '2026-09-04T18:30'});

      await start(
        gateway,
        Stream.value([
          note(
            id: 'n1',
            slot: 7,
            remindAt: '2026-09-04T18:00',
            recurrence: ReminderRecurrence.daily,
          ),
        ]),
        preferences: snoozed,
      );
      await settle();

      expect(gateway.scheduled, [7]);
    });

    test(
      'a snooze whose time passed is pruned and the period takes over',
      () async {
        final gateway = RecordingGateway();
        final snoozed = StubPreferences()
          ..snoozed = const SnoozedOccurrences({'n1': '2026-09-04T09:00'});

        await start(
          gateway,
          Stream.value([
            note(
              id: 'n1',
              slot: 7,
              remindAt: '2026-09-04T18:00',
              recurrence: ReminderRecurrence.daily,
            ),
          ]),
          preferences: snoozed,
        );
        await settle();

        expect(snoozed.snoozed.contains('n1'), isFalse);
      },
    );

    test('a launch with no reminders still cancels the leftovers', () async {
      final gateway = RecordingGateway(pending: const [5]);

      await start(gateway, Stream.value(const []));
      await settle();

      expect(gateway.cancelled, [5]);
      expect(gateway.cancelAllCalls, 0);
    });

    test('a second trigger waits for the pass already running', () async {
      final gateway = RecordingGateway(hold: Completer<void>());
      final notes = StreamController<List<Note>>();
      addTearDown(notes.close);

      await start(gateway, notes.stream);

      notes.add([pending('n1', 1)]);
      await settle();
      expect(gateway.passes, 1, reason: 'the first pass is still held');

      notes.add([pending('n1', 1), pending('n2', 2)]);
      await settle();
      expect(gateway.passes, 1, reason: 'the held pass must finish first');

      gateway.hold!.complete();
      await settle();

      expect(gateway.passes, 2);
      expect(gateway.scheduled, containsAll([1, 2]));
    });

    test('a pass the OS refused is tried again on its own', () async {
      final gateway = RecordingGateway(failsOnId: 1, failsOnce: true);

      await start(gateway, Stream.value([pending('n1', 1)]));
      await settle();
      expect(gateway.scheduled, isEmpty);

      await Future<void>.delayed(reminderRetryDelay(1) * 2);

      expect(gateway.scheduled, [1]);
    });

    test('a sign-out that failed does not cost the next user', () async {
      final gateway = RecordingGateway(throwsOnCancelAll: true);
      final notes = StreamController<List<Note>>();
      addTearDown(notes.close);

      final container = await start(gateway, notes.stream, userId: null);
      await settle();
      expect(gateway.cancelAllCalls, 1);

      container.read(activeUserIdProvider.notifier).set('user-1');
      container.read(reminderSchedulerProvider);
      notes.add([pending('n1', 1)]);
      await settle();

      expect(gateway.scheduled, [1]);
    });

    test('the wait before another try grows and then levels off', () {
      expect(reminderRetryDelay(1), const Duration(seconds: 2));
      expect(reminderRetryDelay(2) > reminderRetryDelay(1), isTrue);
      expect(reminderRetryDelay(20), reminderRetryDelay(_retryDelayCount));
    });

    test('a launch puts every card back with no resume and no edit', () async {
      final gateway = RecordingGateway();
      final notes = StreamController<List<Note>>();
      addTearDown(notes.close);

      // Nobody resumes the app and no note is edited after the launch.
      await start(gateway, notes.stream);
      notes.add([pending('n1', 1), pending('n2', 2)]);
      await settle();

      expect(gateway.scheduled, [1, 2]);
    });

    test('a pass before the notes answer cancels nothing', () async {
      final gateway = RecordingGateway(pending: const [5]);

      final container = await start(gateway, const Stream.empty());
      await container.read(reminderSchedulerProvider.notifier).resyncAll();
      await settle();

      expect(gateway.cancelled, isEmpty);
      expect(gateway.scheduled, isEmpty);
    });

    test(
      'resyncAll reschedules every card and cancels the leftovers',
      () async {
        final gateway = RecordingGateway(pending: [9]);

        final container = await start(
          gateway,
          Stream.value([pending('n1', 1)]),
        );
        await settle();
        expect(gateway.cancelled, [9]);
        expect(gateway.scheduled, [1]);

        // The OS still holds an id no note asks for.
        gateway.pending.clear();
        gateway.pending.add(9);
        await container.read(reminderSchedulerProvider.notifier).resyncAll();

        expect(gateway.cancelled, [9, 9]);
        expect(gateway.scheduled, [1, 1]);
      },
    );

    group('settling a repeating occurrence', () {
      // Daily, anchored yesterday so its next period is tomorrow and the OS
      // repeat is right (one card, not dated rings).
      // The wall clock has minute precision, so build one from its parts.
      final stamp = DateTime.now();
      final nowMinute = DateTime(
        stamp.year,
        stamp.month,
        stamp.day,
        stamp.hour,
        stamp.minute,
      );
      final anchor = nowMinute.subtract(const Duration(days: 1));

      Note daily() => note(
        id: 'n1',
        slot: 7,
        remindAt: toWallClock(anchor),
        recurrence: ReminderRecurrence.daily,
      );

      final nextPeriod = anchor.add(const Duration(days: 2));

      test('puts the next period on the OS at once', () async {
        final gateway = RecordingGateway();
        final preferences = StubPreferences()
          ..snoozed = SnoozedOccurrences({
            'n1': toWallClock(nowMinute.add(const Duration(minutes: 30))),
          });

        final container = await start(
          gateway,
          Stream.value([daily()]),
          preferences: preferences,
          note: daily(),
        );
        await settle();
        // The snooze holds the card at the snoozed time, once.
        expect(gateway.rings.single.repeat, isNull);
        expect(gateway.rings.single.id, 7);

        final repo = container.read(notesRepositoryProvider);
        await handleReminderAction(
          const ReminderAction(
            id: 7,
            type: ReminderActionType.done,
            noteId: 'n1',
          ),
          gateway: gateway,
          repo: repo,
          preferences: preferences,
          onResync: () =>
              container.read(reminderSchedulerProvider.notifier).resyncAll(),
        );

        expect(preferences.snoozed.contains('n1'), isFalse);
        // The next period, with no resume and no note edit.
        final last = gateway.rings.last;
        expect(last.id, 7);
        expect(last.repeat, DateTimeComponents.time);
        expect(last.at, nextPeriod);
      });

      test(
        'dismiss brings the period back after a snoozed occurrence',
        () async {
          final gateway = RecordingGateway();
          final preferences = StubPreferences()
            ..snoozed = SnoozedOccurrences({
              'n1': toWallClock(nowMinute.add(const Duration(minutes: 30))),
            });

          final container = await start(
            gateway,
            Stream.value([daily()]),
            preferences: preferences,
            note: daily(),
          );
          await settle();

          await handleReminderAction(
            const ReminderAction(
              id: 7,
              type: ReminderActionType.dismiss,
              noteId: 'n1',
            ),
            gateway: gateway,
            repo: container.read(notesRepositoryProvider),
            preferences: preferences,
            onResync: () =>
                container.read(reminderSchedulerProvider.notifier).resyncAll(),
          );

          expect(preferences.snoozed.contains('n1'), isFalse);
          expect(gateway.rings.last.repeat, DateTimeComponents.time);
          expect(gateway.rings.last.at, nextPeriod);
        },
      );
    });
  });
}

const int _retryDelayCount = 5;
