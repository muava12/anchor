import 'package:flutter/material.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/motion/motion_speed.dart';
import '../core/network/custom_headers.dart';
import '../core/theme/display_density.dart';
import '../features/settings/domain/app_unlock_method.dart';
import '../features/settings/domain/editor_preferences.dart';
import 'router/app_routes.dart';

part 'app_bootstrap.g.dart';

class AppBootstrap {
  const AppBootstrap({
    this.themeMode = ThemeMode.system,
    this.displayDensity = DisplayDensity.standard,
    this.appLockEnabled = false,
    this.lockGraceMinutes = 5,
    this.unlockMethod = AppUnlockMethod.biometric,
    this.coverWasUp = false,
    this.lastUsedAt,
    this.motionSpeed = MotionSpeed.slow,
    this.editorPreferences = const EditorPreferences(),
    this.foldedChecklistNotes = const [],
    this.openArchivedTags = const [],
    this.userId,
    this.initialRoute = AppRoutes.home,
    this.serverUrl,
    this.allowSelfSignedCert = false,
    this.customHeaders = const [],
  });

  final ThemeMode themeMode;
  final DisplayDensity displayDensity;
  final bool appLockEnabled;
  final int lockGraceMinutes;
  final AppUnlockMethod unlockMethod;

  /// The cover was up the last time the app left the screen.
  final bool coverWasUp;
  final DateTime? lastUsedAt;
  final MotionSpeed motionSpeed;
  final EditorPreferences editorPreferences;

  final List<String> foldedChecklistNotes;
  final List<String> openArchivedTags;
  final String? userId;
  final String initialRoute;
  final String? serverUrl;
  final bool allowSelfSignedCert;
  final List<CustomHeader> customHeaders;
}

/// Overridden in `main` with what `initializeApp` read.
@Riverpod(keepAlive: true)
AppBootstrap appBootstrap(Ref ref) => const AppBootstrap();
