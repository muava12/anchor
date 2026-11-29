import 'package:anchor/core/system/move_task_to_back.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  // Pinned by hand, not imported: the host registers this exact name in
  // MainActivity.kt, and a rename on either side silently breaks the call.
  const systemChannel = MethodChannel('moek.anchor.notex/system');
  // SystemNavigator.pop answers on the platform channel.
  final platformChannel = SystemChannels.platform;

  final hostCalls = <MethodCall>[];
  var popRouteCalls = 0;

  void mockPlatform() {
    messenger.setMockMethodCallHandler(platformChannel, (call) async {
      if (call.method == 'SystemNavigator.pop') popRouteCalls++;
      return null;
    });
  }

  setUp(() {
    hostCalls.clear();
    popRouteCalls = 0;
    messenger.setMockMethodCallHandler(systemChannel, (call) async {
      hostCalls.add(call);
      return true;
    });
    mockPlatform();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(systemChannel, null);
    messenger.setMockMethodCallHandler(platformChannel, null);
  });

  test('the channel constant matches the name MainActivity registers', () {
    expect(moveTaskToBackChannel.name, 'moek.anchor.notex/system');
  });

  test('asks the host to move the task to the back', () async {
    await moveTaskToBack(isAndroid: true);

    expect(hostCalls.map((call) => call.method), ['moveTaskToBack']);
    expect(popRouteCalls, 0);
  });

  test('pops the route when the host does not answer', () async {
    // No host handler: moving the task back is impossible, so the app closes.
    messenger.setMockMethodCallHandler(systemChannel, null);

    await moveTaskToBack(isAndroid: true);

    expect(popRouteCalls, 1);
  });

  test('pops the route on a platform without the Android host', () async {
    await moveTaskToBack(isAndroid: false);

    expect(hostCalls, isEmpty);
    expect(popRouteCalls, 1);
  });
}
