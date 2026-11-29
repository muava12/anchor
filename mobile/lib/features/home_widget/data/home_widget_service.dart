import 'dart:async';
import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../app/router/app_routes.dart';
import '../../../app/router/pending_launch_route.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/logging/log_tags.dart';
import '../../../core/session/active_user_id_provider.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../journal/presentation/journal_providers.dart';
import '../../notes/presentation/notes_controller.dart';
import 'home_widget_payload.dart';

part 'home_widget_service.g.dart';

/// Fully qualified name of the AppWidget provider, which is what
/// `home_widget` resolves with `Class.forName`. It is public so a test can pin
/// it to the receiver in `AndroidManifest.xml`.
const widgetProviderQualifiedName =
    'moek.anchor.notex.widget.NotesWidgetProvider';

@Riverpod(keepAlive: true)
class HomeWidgetSync extends _$HomeWidgetSync {
  Timer? _throttle;
  String? _pending;

  @override
  void build() {
    if (!Platform.isAndroid) return;

    // Wait for auth: a null user while it loads is not a sign-out.
    if (ref.watch(authControllerProvider).isLoading) return;

    final userId = ref.watch(activeUserIdProvider);
    if (userId == null) {
      _push(buildHomeWidgetPayload(const [], loggedIn: false));
      return;
    }

    // The widget lists notes only; journal entries stay in the app.
    final journalTagId = ref.watch(journalTagProvider)?.id;

    ref.listen(allActiveNotesProvider, (_, notes) {
      if (notes case AsyncData(:final value)) {
        _schedule(
          buildHomeWidgetPayload(
            value,
            loggedIn: true,
            journalTagId: journalTagId,
          ),
        );
      }
    }, fireImmediately: true);

    ref.onDispose(() {
      _throttle?.cancel();
      _throttle = null;
      _pending = null;
    });
  }

  void _schedule(String payload) {
    if (_throttle != null) {
      _pending = payload;
      return;
    }
    _push(payload);
    _throttle = Timer(const Duration(milliseconds: 300), () {
      _throttle = null;
      final pending = _pending;
      _pending = null;
      if (pending != null) _schedule(pending);
    });
  }

  Future<void> _push(String payload) async {
    try {
      await HomeWidget.saveWidgetData<String>(homeWidgetNotesKey, payload);
      await HomeWidget.updateWidget(
        qualifiedAndroidName: widgetProviderQualifiedName,
      );
    } catch (e, stack) {
      AppLogger.instance.error(
        LogTags.homeWidget,
        'Failed to push widget data',
        error: e,
        stackTrace: stack,
      );
    }
  }
}

/// Cold-start taps go through `initializeApp`.
@Riverpod(keepAlive: true)
class HomeWidgetLaunchHandler extends _$HomeWidgetLaunchHandler {
  @override
  void build() {
    if (!Platform.isAndroid) return;

    final pending = PendingLaunchRoute(ref);
    final subscription = HomeWidget.widgetClicked.listen((uri) {
      final route = homeWidgetRouteForUri(uri);
      if (route == null) return;
      // Each new-note tap needs its own location to open a fresh draft.
      if (route == AppRoutes.widgetNewNote) {
        pending.open('$route?tap=${DateTime.now().microsecondsSinceEpoch}');
      } else if (route.startsWith(AppRoutes.widgetNewNote)) {
        pending.open('$route&tap=${DateTime.now().microsecondsSinceEpoch}');
      } else {
        pending.open(route);
      }
    });
    ref.onDispose(subscription.cancel);
  }
}
