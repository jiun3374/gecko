import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/utils/relative_time.dart';

void main() {
  final now = DateTime(2025, 6, 10, 12, 0);
  test('relative buckets', () {
    expect(
      relativeTime(now.subtract(const Duration(seconds: 30)), now: now),
      '방금 전',
    );
    expect(
      relativeTime(now.subtract(const Duration(minutes: 5)), now: now),
      '5분 전',
    );
    expect(
      relativeTime(now.subtract(const Duration(hours: 2)), now: now),
      '2시간 전',
    );
    expect(relativeTime(now.subtract(const Duration(days: 1)), now: now), '어제');
    expect(
      relativeTime(now.subtract(const Duration(days: 3)), now: now),
      '3일 전',
    );
  });
}
