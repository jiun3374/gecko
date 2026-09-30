// test/models/scan_session_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/capture_mode.dart';
import 'package:gecko/models/scan_session.dart';

void main() {
  test('uploadScanId JSON 왕복 + 옛 JSON 호환', () {
    final s = ScanSession(
      id: 's1',
      name: '거실',
      createdAt: DateTime(2026, 9, 27),
      captureMode: CaptureMode.photo,
      uploadScanId: 'scan_abc',
    );
    expect(ScanSession.fromJson(s.toJson()).uploadScanId, 'scan_abc');
    final old = s.toJson()..remove('uploadScanId');
    expect(ScanSession.fromJson(old).uploadScanId, isNull);
  });
}
