import 'package:flutter_test/flutter_test.dart';
import 'package:slide/core/config/app_config.dart';

void main() {
  test('default web links preserve the existing SLIDE GitHub Pages subpath',
      () {
    expect(
        AppConfig.webUrl('login').toString(), '${AppConfig.webBaseUrl}login');
    expect(AppConfig.webUrl('/update-password').toString(),
        '${AppConfig.webBaseUrl}update-password');
    expect(AppConfig.webUrl('privacy.html').toString(),
        '${AppConfig.webBaseUrl}privacy.html');
  });
}
