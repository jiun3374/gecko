/// 원 단위 금액을 '₩ 1,234,000' 형태로. 음수면 '-₩ ...'.
String wonFmt(int won) {
  final neg = won < 0;
  final digits = won.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return '${neg ? '-' : ''}₩ $buf';
}
