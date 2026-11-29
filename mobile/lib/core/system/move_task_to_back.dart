import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The channel `MainActivity.kt` registers. Both sides must use this exact
/// name, or every call falls back to closing the app.
@visibleForTesting
const MethodChannel moveTaskToBackChannel = MethodChannel(
  'moek.anchor.notex/system',
);

/// Sends the app to the background instead of finishing it.
///
/// Android's back arrow at the root of a folder leaves the app open in the
/// background, so the note under the finger is still there on return.
///
/// [isAndroid] overrides the platform check, so tests can drive both paths.
Future<void> moveTaskToBack({bool? isAndroid}) async {
  if (!(isAndroid ?? Platform.isAndroid)) {
    await SystemNavigator.pop();
    return;
  }
  try {
    await moveTaskToBackChannel.invokeMethod<bool>('moveTaskToBack');
  } on PlatformException {
    await SystemNavigator.pop();
  } on MissingPluginException {
    await SystemNavigator.pop();
  }
}
