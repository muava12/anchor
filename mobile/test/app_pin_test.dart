import 'package:anchor/features/settings/domain/app_pin.dart';
import 'package:anchor/features/settings/domain/app_pin_attempts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppPin', () {
    test('keeps exactly four digits', () {
      expect(AppPin.tryParse('1234')?.value, '1234');
      expect(AppPin.tryParse('0000')?.value, '0000');
    });

    test('rejects three digits, five digits and anything but a digit', () {
      expect(AppPin.tryParse('123'), isNull);
      expect(AppPin.tryParse('12345'), isNull);
      expect(AppPin.tryParse('12a4'), isNull);
      expect(AppPin.tryParse('12 4'), isNull);
      expect(AppPin.tryParse('-123'), isNull);
      expect(AppPin.tryParse(''), isNull);
    });

    test('two PINs are the same only when the digits match', () {
      expect(AppPin.tryParse('1234'), AppPin.tryParse('1234'));
      expect(AppPin.tryParse('1234'), isNot(AppPin.tryParse('4321')));
    });

    test('never prints the digits', () {
      expect(AppPin.tryParse('1234').toString(), isNot(contains('1234')));
    });
  });

  group('AppPinHasher', () {
    const hasher = AppPinHasher();
    final pin = AppPin.tryParse('1234')!;

    test('accepts the PIN it hashed and refuses another one', () async {
      final record = await hasher.hash(pin);

      expect(await hasher.verify(pin, record), isTrue);
      expect(await hasher.verify(AppPin.tryParse('1235')!, record), isFalse);
    });

    test('salts two records of the same PIN differently', () async {
      final first = await hasher.hash(pin);
      final second = await hasher.hash(pin);

      expect(first.salt, isNot(second.salt));
      expect(first.hash, isNot(second.hash));
    });

    test('refuses a record it cannot read', () async {
      expect(
        await hasher.verify(
          pin,
          const AppPinRecord(salt: 'not base64', hash: 'nor this'),
        ),
        isFalse,
      );
    });

    test('a record survives json', () {
      const record = AppPinRecord(salt: 'c2FsdA==', hash: 'aGFzaA==');

      final back = AppPinRecord.fromJson(record.toJson());

      expect(back?.salt, record.salt);
      expect(back?.hash, record.hash);
      expect(AppPinRecord.fromJson(const {'salt': 1}), isNull);
      expect(AppPinRecord.fromJson(null), isNull);
    });
  });

  group('AppPinAttempts', () {
    final now = DateTime(2025, 1, 1, 12);
    const fresh = AppPinAttempts();

    test('four wrong PINs leave the keys working', () {
      var attempts = fresh;
      for (var index = 0; index < 4; index++) {
        attempts = attempts.afterFailure(now);
      }

      expect(attempts.failed, 4);
      expect(attempts.isLocked(now), isFalse);
      expect(attempts.triesLeft, 1);
    });

    test('the fifth failure waits 30 s and each further one doubles it', () {
      var attempts = fresh;
      for (var index = 0; index < 4; index++) {
        attempts = attempts.afterFailure(now);
      }

      final waits = <int>[];
      for (var index = 0; index < 6; index++) {
        attempts = attempts.afterFailure(now);
        waits.add(attempts.waitAt(now)!.inSeconds);
      }

      expect(waits, [30, 60, 120, 240, 300, 300]);
      expect(attempts.isLocked(now), isTrue);
    });

    test('the wait ends on its own', () {
      var attempts = fresh;
      for (var index = 0; index < 5; index++) {
        attempts = attempts.afterFailure(now);
      }

      expect(attempts.isLocked(now.add(const Duration(seconds: 29))), isTrue);
      expect(attempts.isLocked(now.add(const Duration(seconds: 30))), isFalse);
      expect(attempts.waitAt(now.add(const Duration(seconds: 30))), isNull);
    });

    test('a success clears the count and the wait', () {
      final attempts = fresh
          .afterFailure(now)
          .afterFailure(now)
          .afterFailure(now)
          .afterFailure(now)
          .afterFailure(now)
          .cleared;

      expect(attempts.failed, 0);
      expect(attempts.lockedUntil, isNull);
      expect(attempts.isLocked(now), isFalse);
    });

    test('json keeps the count and the wait', () {
      final attempts = fresh.afterFailure(now).afterFailure(now);
      final back = AppPinAttempts.fromJson(attempts.toJson());

      expect(back.failed, attempts.failed);
      expect(back.lockedUntil, attempts.lockedUntil);
      expect(AppPinAttempts.fromJson('nonsense').failed, 0);
    });
  });
}
