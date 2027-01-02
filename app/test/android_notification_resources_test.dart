import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android manifest retains the icon used during push registration', () {
    const main = 'android/app/src/main';
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    final notifications =
        File('lib/core/services/notification_service.dart').readAsStringSync();
    expect(manifest, contains('android:resource="@drawable/ic_stat_slide"'));
    expect(notifications,
        contains("AndroidInitializationSettings('ic_stat_slide')"));
    for (final dpi in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(File('$main/res/drawable-$dpi/ic_stat_slide.png').lengthSync(),
          greaterThan(0));
    }
  });
}
