import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_routes.dart';

/// The path of the page on screen.
///
/// The router writes it and the lock gate reads it: the picture the system
/// keeps of the app depends on which page the person left, because a note that
/// is open is the one place the app shows itself in the app switcher.
class RouteLocation extends Notifier<String> {
  @override
  String build() => AppRoutes.home;

  /// Records the page the router just moved to.
  void set(String path) {
    if (state != path) state = path;
  }
}

final routeLocationProvider = NotifierProvider<RouteLocation, String>(
  RouteLocation.new,
  name: 'routeLocationProvider',
);
