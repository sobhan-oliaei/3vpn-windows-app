import 'package:flutter_test/flutter_test.dart';
import 'package:threevpn/format.dart';

void main() {
  group('formatBytes', () {
    test('gigabytes in Persian', () {
      expect(formatBytes(50 * 1024 * 1024 * 1024), contains('گیگابایت'));
      expect(formatBytes(50 * 1024 * 1024 * 1024), contains('۵۰'));
    });
    test('null is unknown', () {
      expect(formatBytes(null), 'نامشخص');
    });
  });

  group('formatRemainingTime', () {
    test('days and hours', () {
      final now = DateTime(2026, 1, 1);
      final expire = now.add(const Duration(days: 23, hours: 4));
      expect(formatRemainingTime(expire, now: now), '۲۳ روز و ۴ ساعت');
    });
    test('expired', () {
      final now = DateTime(2026, 1, 2);
      expect(formatRemainingTime(DateTime(2026, 1, 1), now: now), 'منقضی شده');
    });
    test('unlimited', () {
      expect(formatRemainingTime(null), 'نامحدود');
    });
  });

  group('server names', () {
    test('flag extraction and cleaning', () {
      expect(flagOf('🇩🇪 Germany 1'), '🇩🇪');
      expect(cleanServerName('🇩🇪 Germany 1'), 'Germany 1');
      expect(flagOf('Germany'), isNull);
    });
  });

  test('fa digits', () {
    expect(fa('123.5'), '۱۲۳٫۵');
  });
}
