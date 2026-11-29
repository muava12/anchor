import 'dart:io';

import 'package:anchor/features/home_widget/data/home_widget_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// `home_widget` resolves the provider with `Class.forName(qualifiedAndroidName)`,
/// so this name must match the receiver that `AndroidManifest.xml` declares
/// inside the namespace that `build.gradle.kts` sets.
void main() {
  group('widgetProviderQualifiedName', () {
    test('is the class the home_widget plugin must find on Android', () {
      expect(
        widgetProviderQualifiedName,
        'moek.anchor.notex.widget.NotesWidgetProvider',
      );
    });

    test('matches the provider declared in AndroidManifest.xml', () {
      final namespace = RegExp(r'namespace\s*=\s*"([^"]+)"')
          .firstMatch(File('android/app/build.gradle.kts').readAsStringSync())
          ?.group(1);
      final declared = RegExp(r'<receiver\s+android:name="\.widget\.([^"]+)"')
          .firstMatch(
            File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
          )
          ?.group(1);

      expect(namespace, isNotNull, reason: 'namespace in build.gradle.kts');
      expect(declared, isNotNull, reason: 'widget receiver in the manifest');
      expect(widgetProviderQualifiedName, '$namespace.widget.$declared');
    });
  });
}
