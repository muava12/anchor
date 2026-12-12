/// How the app lock asks the person in.
///
/// The app PIN is always set when the lock is on, so it is always a way in.
/// The device's own prompt is an addition, never a requirement.
enum AppUnlockMethod {
  /// The device asks for the fingerprint or face first, and its "Use PIN"
  /// answer opens the app PIN pad. A device that cannot prompt falls back to
  /// the pad on its own.
  biometric('biometric'),

  /// The app PIN pad, and nothing else.
  pin('pin');

  const AppUnlockMethod(this.storageValue);

  /// What a [PreferencesRepository] keeps; the name is on disk, so it must not
  /// follow a Dart rename.
  final String storageValue;

  /// The stored value, with the default for anything unknown or empty.
  static AppUnlockMethod fromStorage(String? value) =>
      value == pin.storageValue ? pin : biometric;
}
