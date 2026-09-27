import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/home/home_provider.dart';
import 'package:gecko/models/capture_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('처리가 시작되면 이어 올리기용 서버 스캔 ID를 지운다', () async {
    final home = HomeProvider();
    final id = await home.createSession('거실', CaptureMode.photo);
    await home.updateSessionUploadScanId(id, 'scan_abc');
    expect(home.getSession(id)!.uploadScanId, 'scan_abc');

    await home.clearSessionUploadScanId(id);
    expect(home.getSession(id)!.uploadScanId, isNull);

    final reloaded = HomeProvider();
    await reloaded.loadSessions();
    expect(reloaded.getSession(id)!.uploadScanId, isNull);
  });
}
