import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Answers the system's back question with the state of the cover.
///
/// The cover is drawn above the app's navigator, not as a route, so a back
/// arrow would otherwise pop the page hiding under it, or close the app and let
/// the next start walk in. The binding asks its observers in the order they
/// registered, so this must be added before the app widget builds its own.
class LockBackObserver with WidgetsBindingObserver {
  LockBackObserver(this.readsCover);

  /// Whether the cover is up right now.
  final bool Function() readsCover;

  /// The back arrow, and Android's back gesture before Android 13.
  @override
  Future<bool> didPopRoute() async => readsCover();

  /// Android 13's predictive back asks the same question as a gesture.
  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => readsCover();
}
