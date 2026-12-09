import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/app/app.dart';

void main() {
  group('AppTheme', () {
    test('light has light brightness', () {
      expect(AppTheme.light.colorScheme.brightness, Brightness.light);
    });

    test('dark has dark brightness', () {
      expect(AppTheme.dark.colorScheme.brightness, Brightness.dark);
    });
  });
}
