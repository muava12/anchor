import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

/// A four digit app PIN.
///
/// [tryParse] is the only way to make one, so a PIN that is not exactly four
/// digits cannot be held in a variable.
class AppPin {
  const AppPin._(this.value);

  /// Always four digits, `0000` to `9999`.
  final String value;

  static const int length = 4;

  static const int _zero = 0x30;
  static const int _nine = 0x39;

  /// The PIN [input] holds, or null when it is not exactly four digits.
  static AppPin? tryParse(String input) {
    if (input.length != length) return null;
    for (var index = 0; index < length; index++) {
      final code = input.codeUnitAt(index);
      if (code < _zero || code > _nine) return null;
    }
    return AppPin._(input);
  }

  @override
  bool operator ==(Object other) => other is AppPin && other.value == value;

  @override
  int get hashCode => value.hashCode;

  /// Keeps the digits out of a log line or an error report.
  @override
  String toString() => 'AppPin(****)';
}

/// What the device keeps in place of the PIN: a salt and a hash.
class AppPinRecord {
  const AppPinRecord({required this.salt, required this.hash});

  /// Base64 of the random bytes the hash was made with.
  final String salt;

  /// Base64 of the key the hash made.
  final String hash;

  Map<String, Object?> toJson() => {'salt': salt, 'hash': hash};

  /// The record [json] holds, or null when it is not one.
  static AppPinRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final salt = json['salt'];
    final hash = json['hash'];
    if (salt is! String || hash is! String) return null;
    if (salt.isEmpty || hash.isEmpty) return null;
    return AppPinRecord(salt: salt, hash: hash);
  }
}

/// Turns a PIN into a salted hash.
///
/// PBKDF2 is slow on purpose: a guess costs a fraction of a second, so trying
/// every four digit PIN takes too long to be worth it.
class AppPinHasher {
  const AppPinHasher();

  /// The cost parameters live here and nowhere else.
  static const int _iterations = 100000;
  static const int _saltBytes = 16;
  static const int _keyBytes = 32;

  static final Random _random = Random.secure();

  Future<AppPinRecord> hash(AppPin pin) async {
    final salt = List<int>.generate(_saltBytes, (_) => _random.nextInt(256));
    final key = await _derive(pin, salt);
    return AppPinRecord(salt: base64Encode(salt), hash: base64Encode(key));
  }

  /// True when [pin] is the one that made [record].
  ///
  /// A record that cannot be read counts as a wrong PIN, never as a match.
  Future<bool> verify(AppPin pin, AppPinRecord record) async {
    final List<int> salt;
    final List<int> expected;
    try {
      salt = base64Decode(record.salt);
      expected = base64Decode(record.hash);
    } on FormatException {
      return false;
    }
    if (salt.isEmpty || expected.isEmpty) return false;
    final key = await _derive(pin, salt);
    return _constantTimeEquals(key, expected);
  }

  Future<List<int>> _derive(AppPin pin, List<int> salt) async {
    // A background isolate, so the keypad does not freeze while the rounds run.
    return compute(deriveAppPinKey, (pin: pin.value, salt: salt));
  }

  /// Compares every byte, so the time taken says nothing about how near a
  /// guess was.
  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var index = 0; index < a.length; index++) {
      difference |= a[index] ^ b[index];
    }
    return difference == 0;
  }
}

/// Derives the key that [AppPinHasher] stores.
///
/// A top level function, so [compute] can send it to another isolate.
Future<List<int>> deriveAppPinKey(({String pin, List<int> salt}) input) async {
  final algorithm = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: AppPinHasher._iterations,
    bits: AppPinHasher._keyBytes * 8,
  );
  final key = await algorithm.deriveKey(
    secretKey: SecretKey(utf8.encode(input.pin)),
    nonce: input.salt,
  );
  return key.extractBytes();
}
