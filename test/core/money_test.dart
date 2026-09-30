import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/utils/money.dart';

void main() {
  test('won format with commas', () {
    expect(wonFmt(0), '₩ 0');
    expect(wonFmt(1234000), '₩ 1,234,000');
    expect(wonFmt(-100000), '-₩ 100,000');
  });
}
