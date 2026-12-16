import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The channel `MainActivity.kt` registers.
@visibleForTesting
const MethodChannel systemChannel = MethodChannel('moek.anchor.notex/system');

/// Whether the system may keep a picture of the app for the app switcher.
///
/// The lock cover hides the app when it leaves the screen, but only after the
/// pause reaches Dart, which a heavy screen can outrun. So the picture is
/// turned off for the pages that must never appear there, and left on for the
/// one page that may: a note the person is reading.
bool hidesAppInRecents(String path) {
  if (path.startsWith('/note')) return false;
  if (path.startsWith('/widget/note')) return false;
  if (path.startsWith('/login') || path.startsWith('/register')) return false;
  // Everything else, the journal above all, keeps its picture to itself.
  return true;
}

/// Asks Android 13 and later to keep the app out of the app switcher picture.
///
/// Older systems have no such switch: the cover is then the only thing that
/// hides the app, exactly as before.
///
/// [isAndroid] overrides the platform check, so tests can drive both paths.
Future<void> setRecentsScreenshot({
  required bool enabled,
  bool? isAndroid,
}) async {
  if (!(isAndroid ?? Platform.isAndroid)) return;
  try {
    await systemChannel.invokeMethod<void>('setRecentsScreenshot', enabled);
  } on PlatformException {
    // An older system without the switch: the cover still covers.
  } on MissingPluginException {
    // No host to ask: a test, or a platform without the channel.
  }
}

/// The gate asks through this, so a test can record the asks.
class RecentsScreenshot {
  const RecentsScreenshot();

  Future<void> set({required bool enabled}) =>
      setRecentsScreenshot(enabled: enabled);
}

final recentsScreenshotProvider = Provider<RecentsScreenshot>(
  (ref) => const RecentsScreenshot(),
  name: 'recentsScreenshotProvider',
);
