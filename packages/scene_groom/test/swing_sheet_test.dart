import 'package:scene_groom/src/swing_sheet.dart';
import 'package:test/test.dart';

void main() {
  test(
    'coats get places of their own, and the sheet keeps them as it grows',
    () {
      final sheet = SwingSheet.shared;
      final first = sheet.take(1200);
      sheet.values[4 * first] = 7;
      final height = sheet.height;
      final others = [for (var i = 0; i < 20; i++) sheet.take(1200)];
      expect(sheet.height, greaterThan(height));
      expect(sheet.values[4 * first], 7);
      final sorted = [first, ...others]..sort();
      for (var i = 1; i < sorted.length; i++) {
        expect(sorted[i] - sorted[i - 1], greaterThanOrEqualTo(1200));
      }
      // A place that was given back is used again and starts at rest.
      sheet.give(first, 1200);
      expect(sheet.take(1200), first);
      expect(sheet.values.sublist(4 * first, 4 * first + 4), [0, 0, 0, 1]);
    },
  );
}
