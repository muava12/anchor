import 'package:anchor/features/reminders/data/notification_gateway.dart';
import 'package:anchor/features/reminders/data/reminder_actions.dart';
import 'package:anchor/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final english = lookupAppLocalizations(const Locale('en'));

  group('notification grouping', () {
    // Android bundles the cards of one app into a single "Notesx" row when
    // they share no group key. A key per card keeps them apart.
    test('each card gets its own group key', () {
      final first = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        groupId: 7,
      );
      final second = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        groupId: 8,
      );

      expect(first.groupKey, isNotNull);
      expect(first.groupKey, isNot(second.groupKey));
    });

    test('a re-post of the same card keeps its group key', () {
      final posted = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        groupId: 7,
      );
      final reposted = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        groupId: 7,
      );

      expect(reposted.groupKey, posted.groupKey);
    });

    test('the silent tier is ungrouped too', () {
      final details = LocalNotificationGateway.detailsForTier(
        NotificationTier.silent,
        english,
        groupId: 3,
      );

      expect(details.groupKey, isNotNull);
    });
  });

  group('reminder channel tiers', () {
    test('the important tier maps to the reminders channel at MAX', () {
      final details = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
      );

      expect(details.channelId, 'reminders');
      expect(details.importance, Importance.max);
      expect(details.priority, Priority.max);
      expect(details.channelName, 'Reminders');
    });

    test('the silent tier maps to the pinned_notes channel at MIN', () {
      final details = LocalNotificationGateway.detailsForTier(
        NotificationTier.silent,
        english,
      );

      expect(details.channelId, 'pinned_notes');
      expect(details.importance, Importance.min);
      expect(details.priority, Priority.min);
      expect(details.channelName, 'Pinned notes');
    });

    test('both tiers use the check small icon', () {
      // The small icon is masked to alpha by Android. Both tiers point at
      // one vector, a bare tick, so the card reads as a task and the glyph
      // still survives the 16 px status bar.
      for (final tier in [
        NotificationTier.important,
        NotificationTier.silent,
      ]) {
        final details = LocalNotificationGateway.detailsForTier(tier, english);
        expect(details.icon, 'ic_stat_check', reason: '$tier');
      }
    });

    test('channel names and descriptions come from l10n', () {
      expect(english.reminderChannelName, 'Reminders');
      expect(english.reminderChannelDescription, isNotEmpty);
      expect(english.pinnedChannelName, 'Pinned notes');
      expect(english.pinnedChannelDescription, isNotEmpty);
    });

    test('new notifications default to the important tier', () {
      final notification = ScheduledNotification(
        id: 1,
        title: 'Pick up milk',
        body: 'On your way home',
        at: DateTime(2026, 11, 19, 8),
        repeat: null,
        payload: 'note-1',
      );

      expect(notification.tier, NotificationTier.important);
    });

    test('a silent notification keeps its tier', () {
      final notification = ScheduledNotification(
        id: 2,
        title: 'Pinned',
        body: 'Quiet nudge',
        at: DateTime(2026, 11, 19, 9),
        repeat: null,
        payload: 'note-2',
        tier: NotificationTier.silent,
      );

      expect(notification.tier, NotificationTier.silent);
    });

    test('the important tier is individual: never a group summary', () {
      final details = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        bigText: 'Two litres of oat milk, and a bagel while you are there.',
        groupId: 9,
      );

      // The card carries its own key so it stands alone, and it is never the
      // summary that would collect the others behind it.
      expect(details.groupKey, 'anchor.notex.note:9');
      expect(details.setAsGroupSummary, isFalse);
    });

    test('reminders use the expanded BigText style with the full body', () {
      const body = 'Two litres of oat milk, and a bagel while you are there.';
      final details = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        bigText: body,
      );

      final style = details.styleInformation;
      expect(style, isA<BigTextStyleInformation>());
      expect((style! as BigTextStyleInformation).bigText, body);
    });

    test('the important tier stays ongoing until it is handled', () {
      final important = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        bigText: 'body',
      );
      final silent = LocalNotificationGateway.detailsForTier(
        NotificationTier.silent,
        english,
        bigText: 'body',
      );

      expect(important.ongoing, isTrue);
      expect(silent.ongoing, isFalse);
    });

    test('a quiet notification carries no buttons', () {
      final details = LocalNotificationGateway.detailsForTier(
        NotificationTier.silent,
        english,
        bigText: 'body',
      );

      expect(details.actions, isNull);
    });

    test('a reminder carries done, snooze and dismiss', () {
      final details = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        bigText: 'body',
        actions: reminderActions(english),
      );

      expect(details.actions?.map((action) => action.id).toList(), [
        'reminder_done',
        'reminder_snooze',
        'reminder_dismiss',
      ]);
    });

    test('swiping a reminder away is reported as dismiss', () {
      final important = LocalNotificationGateway.detailsForTier(
        NotificationTier.important,
        english,
        bigText: 'body',
      );
      final silent = LocalNotificationGateway.detailsForTier(
        NotificationTier.silent,
        english,
        bigText: 'body',
      );

      expect(important.dismissIsolate, NotificationDismissedIsolate.main);
      expect(silent.dismissIsolate, isNull);
    });
  });

  group('the native stack leaves a posted card alone', () {
    const channel = MethodChannel('moek.anchor.notex/reminder_actions');
    TestDefaultBinaryMessenger messenger() =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    late _MockPlugin plugin;
    late List<String> calls;

    setUp(() {
      plugin = _MockPlugin();
      calls = <String>[];
      messenger().setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return true;
      });
      addTearDown(() => messenger().setMockMethodCallHandler(channel, null));
    });

    ScheduledNotification reminder(int id) => ScheduledNotification(
      id: id,
      title: 'Shopping',
      body: 'milk',
      at: DateTime.now().add(const Duration(hours: 1)),
      repeat: null,
      payload: 'n1',
      recurrence: 'none',
    );

    test(
      'a reminder the plugin still holds is retired from the plugin',
      () async {
        when(() => plugin.pendingNotificationRequests()).thenAnswer(
          (_) async => [
            const PendingNotificationRequest(7, 'Shopping', 'milk', 'n1'),
          ],
        );
        when(
          () => plugin.cancel(id: any(named: 'id')),
        ).thenAnswer((_) async {});

        final gateway = LocalNotificationGateway(
          plugin,
          armNativeReminders: true,
        );
        await gateway.schedule(reminder(7));

        expect(calls, contains('armReminder'));
        verify(() => plugin.cancel(id: 7)).called(1);
      },
    );

    test('a card the shade is showing is never cancelled', () async {
      // The plugin holds nothing for this id: the card on screen was posted
      // natively, and the plugin's cancel would remove it from the shade.
      when(
        () => plugin.pendingNotificationRequests(),
      ).thenAnswer((_) async => []);
      when(() => plugin.cancel(id: any(named: 'id'))).thenAnswer((_) async {});

      final gateway = LocalNotificationGateway(
        plugin,
        armNativeReminders: true,
      );
      await gateway.schedule(reminder(9));

      expect(calls, contains('armReminder'));
      verifyNever(() => plugin.cancel(id: any(named: 'id')));
      verify(() => plugin.pendingNotificationRequests()).called(1);
    });
  });
}
