import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/features/settings/domain/app_pin.dart';
import 'package:anchor/features/settings/domain/app_pin_attempts.dart';
import 'package:mocktail/mocktail.dart';

/// Stands in for a real [AppPinAttempts] in mocktail's argument matchers.
class _FallbackAttempts extends Fake implements AppPinAttempts {}

/// A [PreferencesRepository] that keeps the app PIN in memory.
///
/// Everything the app lock and the PIN pad read or write is real enough to
/// survive a check, so a test sees what the code actually saved.
class FakePinPreferences extends Mock implements PreferencesRepository {
  FakePinPreferences({
    this.record,
    this.attempts = const AppPinAttempts(),
  }) {
    registerFallbackValue(_FallbackAttempts());
    registerFallbackValue(DateTime(2000));
    when(() => getAppPinRecord()).thenAnswer((_) async => record);
    when(() => setAppPinRecord(captureAny())).thenAnswer((invocation) async {
      record = invocation.positionalArguments.first as AppPinRecord?;
    });
    when(() => getAppPinAttempts()).thenAnswer((_) async => attempts);
    when(() => setAppPinAttempts(captureAny())).thenAnswer((invocation) async {
      attempts = invocation.positionalArguments.first as AppPinAttempts;
    });
    when(() => setAppLockEnabled(any())).thenAnswer((_) async {});
    when(() => setLastUnlockedAt(captureAny())).thenAnswer((_) async {});
    when(() => setLockGraceMinutes(any())).thenAnswer((_) async {});
    when(() => setMotionSpeedName(any())).thenAnswer((_) async {});
    when(() => setThemeMode(any())).thenAnswer((_) async {});
    when(() => setDisplayDensity(any())).thenAnswer((_) async {});
    when(() => setSortChecklistItems(any())).thenAnswer((_) async {});
    when(() => setNoteFont(any())).thenAnswer((_) async {});
    when(() => setNoteTextSize(any())).thenAnswer((_) async {});
    when(getBackupFolder).thenAnswer((_) async => null);
    when(getBackupAutomatic).thenAnswer((_) async => true);
    when(getBackupPeriodDays).thenAnswer((_) async => 7);
    when(getBackupKeepFiles).thenAnswer((_) async => 3);
    when(getBackupPassword).thenAnswer((_) async => null);
    when(getBackupLastAt).thenAnswer((_) async => null);
  }

  /// Null until a PIN is made.
  AppPinRecord? record;

  AppPinAttempts attempts;
}

/// The record for [pin], as [FastPinHasher] saves it.
AppPinRecord recordFor(String pin) => AppPinRecord(salt: 'salt', hash: pin);

/// A hasher that keeps the digits, so a widget test runs in milliseconds.
///
/// The real [AppPinHasher] is covered by the unit tests in `app_pin_test.dart`.
class FastPinHasher extends AppPinHasher {
  const FastPinHasher();

  @override
  Future<AppPinRecord> hash(AppPin pin) async => recordFor(pin.value);

  @override
  Future<bool> verify(AppPin pin, AppPinRecord record) async =>
      pin.value == record.hash;
}
