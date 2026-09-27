# ARCore 사진 자동 촬영 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 사진 모드 촬영을 ARCore 포즈 기반 자동 셔터로 바꾸고, 사진마다 포즈를 기록해 `poses.json`과 함께 나눠 올린다.

**Architecture:** Flutter가 UI·셔터 판정·저장·업로드를 맡고, Kotlin 네이티브는 ARCore 세션·프리뷰 렌더·프레임 저장만 한다. 둘은 PlatformView(`gecko/ar_capture_view`) + MethodChannel(`gecko/ar_capture`) + EventChannel(`gecko/ar_capture/events`)로 연결된다. 새 서버 업로드 계약은 `FeatureFlags.scanApiV2` 뒤에 둔다.

**Tech Stack:** Flutter 3.41 / Dart 3.7+, Provider, GoRouter, Dio 5, ARCore `com.google.ar:core:1.56.0`, Kotlin + GLES20, `wakelock_plus`.

**Spec:** `docs/superpowers/specs/2026-09-27-ar-photo-capture-design.md`

## Global Constraints

- Android만 구현한다. iOS에서는 채널 호출이 `MissingPluginException`이면 "미지원"으로 처리한다.
- `applicationId = com.gecko.scan`, `minSdk = 25`, ABI `arm64-v8a` 유지.
- ARCore는 AR Optional: 매니페스트에 `<meta-data android:name="com.google.ar.core" android:value="optional"/>`만 넣고 `uses-feature android.hardware.camera.ar`는 넣지 않는다.
- 색은 `GeckoColors`만 쓴다. `Color(0xFF...)` 리터럴, `Colors.xxx` 금지(CLAUDE.md).
- 사진은 센서 원래 방향(가로)으로 저장하고 회전 보정하지 않는다. intrinsics도 그 기준.
- poses.json의 `rotation`은 OpenCV camera-to-world(`R_cv = R_gl · diag(1,−1,−1)`), `position`은 ARCore 월드 좌표 그대로, 단위 미터.
- 셔터 초기값: 0.25m 또는 12°, 속도 0.6m/s·45°/s, 간격 0.4초, 밝기 0.15, 선명도 60, 제자리 회전 60°/0.15m, 한 바퀴 3m/0.5m, 장수 30/80/200.
- 서버 학습 iterations 기본값 15000 (`ApiConstants.defaultIterations`).
- 커밋 메시지 접두어 `feat:`/`fix:`/`refactor:`/`docs:`, 한국어 설명, 끝에 Co-Authored-By와 Claude-Session 줄.
- 완료 기준: `flutter analyze` 클린, `flutter test` 전부 통과, `flutter build apk --release --no-tree-shake-icons` 성공.

## Review Focus

1. **기존 사진이 있는 세션에 다시 들어와 이어 찍을 때** 파일 번호가 덮어쓰이지 않고, segment가 기존 최대 + 1이어야 한다. (Task 6 테스트)
2. **촬영 중 뒤로가기** 시 이미 찍은 사진이 사라지지 않고 확인 다이얼로그가 떠야 한다. (Task 7 테스트)
3. **업로드가 중간에 끊긴 뒤 다시 올릴 때** 서버가 이미 받은 파일은 건너뛰어야 한다. (Task 8 테스트)
4. **서버가 413을 돌려줄 때** 배치를 줄여 계속하고, 1장에서도 413이면 에러로 끝나야 한다. (Task 8 테스트)
5. **포즈 필드가 없는 옛 사진 JSON**이 그대로 로드되고, 포즈 없는 사진만 있으면 poses.json을 만들지 않아야 한다. (Task 3 테스트)

---

## File Structure

| 파일 | 책임 |
|---|---|
| `lib/services/ar_capture/pose_math.dart` | 거리, 쿼터니언 각도, 쿼터니언→행렬, GL→CV 변환, 전방 벡터 |
| `lib/services/ar_capture/ar_pose_event.dart` | 채널 이벤트/촬영 결과 데이터 클래스 |
| `lib/services/ar_capture/shot_trigger.dart` | 자동 셔터 판정 (순수 로직) |
| `lib/services/ar_capture/ar_capture_channel.dart` | `ArCaptureApi` 인터페이스 + MethodChannel 구현 |
| `lib/models/capture_pose.dart` | 사진 1장의 포즈+intrinsics |
| `lib/models/photo.dart` (수정) | optional `pose`, `sharpness` |
| `lib/core/utils/file_name.dart` | 경로에서 파일명 추출 |
| `lib/services/poses_exporter.dart` | poses.json 생성 |
| `android/.../arcapture/*.kt` | ARCore 세션, 렌더, 프레임 저장, 채널 |
| `lib/features/capture/ar_capture_provider.dart` | 촬영 상태 |
| `lib/features/capture/ar_capture_screen.dart` + `widgets/*` | 촬영 화면 |
| `lib/services/batch_uploader.dart` | 새 계약 배치 업로드 |
| `lib/services/api_service.dart` (수정) | 새 계약 HTTP + poses 필드 |
| `lib/repositories/scan_repository.dart` (수정) | 경로 분기 + poses.json |
| `lib/features/upload/*` (수정) | 장수 진행률, 이어 올리기 |
| `lib/features/capture/capture_provider.dart`, `capture_screen.dart` (수정) | 영상 전용으로 축소 |

---

### Task 1: 포즈 수학 + CapturePose 모델

**Files:**
- Create: `lib/services/ar_capture/pose_math.dart`
- Create: `lib/models/capture_pose.dart`
- Test: `test/services/pose_math_test.dart`

**Interfaces:**
- Produces: `double distance3(List<double> a, List<double> b)`, `double quatAngleDeg(List<double> a, List<double> b)`, `List<List<double>> quatToMatrix(List<double> q)`, `List<List<double>> glToCvRotation(List<List<double>> r)`, `List<double> forwardXZ(List<double> q)`; `class CapturePose { List<double> position; List<double> rotation; int width, height; double fx, fy, cx, cy; int segment; int timestampNs; toJson(); fromJson() }`. 쿼터니언은 항상 `[x, y, z, w]`.

- [ ] **Step 1: Write the failing test**

```dart
// test/services/pose_math_test.dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/capture_pose.dart';
import 'package:gecko/services/ar_capture/pose_math.dart';

void main() {
  final s = math.sqrt(0.5);
  final identity = [0.0, 0.0, 0.0, 1.0];
  final yaw90 = [0.0, s, 0.0, s]; // Y축 90°

  test('distance3', () {
    expect(distance3([0, 0, 0], [3, 4, 0]), closeTo(5, 1e-9));
  });

  test('quatAngleDeg: 같은 회전 0°, Y축 90°', () {
    expect(quatAngleDeg(identity, identity), closeTo(0, 1e-6));
    expect(quatAngleDeg(identity, yaw90), closeTo(90, 1e-6));
    // q와 -q는 같은 회전
    expect(quatAngleDeg(yaw90, yaw90.map((v) => -v).toList()),
        closeTo(0, 1e-6));
  });

  test('quatToMatrix: Y축 90°', () {
    final m = quatToMatrix(yaw90);
    final expected = [
      [0.0, 0.0, 1.0],
      [0.0, 1.0, 0.0],
      [-1.0, 0.0, 0.0],
    ];
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 3; c++) {
        expect(m[r][c], closeTo(expected[r][c], 1e-9), reason: 'r$r c$c');
      }
    }
  });

  test('glToCvRotation: 2,3열 부호 반전', () {
    final cv = glToCvRotation(quatToMatrix(identity));
    expect(cv, [
      [1.0, -0.0, -0.0],
      [0.0, -1.0, -0.0],
      [0.0, -0.0, -1.0],
    ]);
  });

  test('forwardXZ: 기본 자세는 -Z를 본다', () {
    final f = forwardXZ(identity);
    expect(f[0], closeTo(0, 1e-9));
    expect(f[1], closeTo(-1, 1e-9));
  });

  test('CapturePose JSON 왕복', () {
    const p = CapturePose(
      position: [1, 2, 3],
      rotation: [0, 0, 0, 1],
      width: 1920,
      height: 1080,
      fx: 1450.5,
      fy: 1451.0,
      cx: 960,
      cy: 540,
      segment: 2,
      timestampNs: 123456789,
    );
    final back = CapturePose.fromJson(p.toJson());
    expect(back.position, [1, 2, 3]);
    expect(back.rotation, [0, 0, 0, 1]);
    expect(back.width, 1920);
    expect(back.fx, 1450.5);
    expect(back.segment, 2);
    expect(back.timestampNs, 123456789);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/services/pose_math_test.dart`
Expected: FAIL (파일/심볼 없음)

- [ ] **Step 3: Write implementation**

```dart
// lib/services/ar_capture/pose_math.dart
import 'dart:math' as math;

/// 두 3D 점 사이 거리(미터).
double distance3(List<double> a, List<double> b) {
  final dx = a[0] - b[0];
  final dy = a[1] - b[1];
  final dz = a[2] - b[2];
  return math.sqrt(dx * dx + dy * dy + dz * dz);
}

/// 두 쿼터니언([x,y,z,w]) 사이 회전 각도(도, 0~180).
double quatAngleDeg(List<double> a, List<double> b) {
  final na = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2] + a[3] * a[3]);
  final nb = math.sqrt(b[0] * b[0] + b[1] * b[1] + b[2] * b[2] + b[3] * b[3]);
  if (na == 0 || nb == 0) return 0;
  final dot =
      ((a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]) / (na * nb))
          .abs()
          .clamp(0.0, 1.0);
  return 2 * math.acos(dot) * 180 / math.pi;
}

/// 쿼터니언([x,y,z,w]) → 3x3 회전행렬(행 우선).
List<List<double>> quatToMatrix(List<double> q) {
  final x = q[0], y = q[1], z = q[2], w = q[3];
  return [
    [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
    [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
    [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
  ];
}

/// OpenGL 카메라(+Y 위, -Z 전방) camera-to-world 회전을
/// OpenCV/COLMAP 카메라(+Y 아래, +Z 전방) 기준으로 바꾼다.
/// R_cv = R_gl · diag(1, -1, -1) → 2, 3열 부호 반전.
List<List<double>> glToCvRotation(List<List<double>> r) => [
      for (final row in r) [row[0], -row[1], -row[2]],
    ];

/// 카메라가 바라보는 방향의 XZ 평면 성분([x, z]). 미니맵 방향 표시용.
List<double> forwardXZ(List<double> q) {
  final m = quatToMatrix(q);
  // GL 카메라 전방은 -Z → 월드 전방 = -(3열)
  final fx = -m[0][2];
  final fz = -m[2][2];
  final n = math.sqrt(fx * fx + fz * fz);
  if (n < 1e-9) return [0, -1];
  return [fx / n, fz / n];
}
```

```dart
// lib/models/capture_pose.dart

/// 사진 1장을 찍은 순간의 카메라 포즈 + intrinsics.
/// position/rotation은 ARCore 원본(OpenGL 규약, 미터, 쿼터니언 [x,y,z,w]).
/// OpenCV 변환은 poses.json을 만들 때 한 번만 한다.
class CapturePose {
  final List<double> position;
  final List<double> rotation;
  final int width;
  final int height;
  final double fx;
  final double fy;
  final double cx;
  final double cy;
  final int segment;
  final int timestampNs;

  const CapturePose({
    required this.position,
    required this.rotation,
    required this.width,
    required this.height,
    required this.fx,
    required this.fy,
    required this.cx,
    required this.cy,
    required this.segment,
    required this.timestampNs,
  });

  Map<String, dynamic> toJson() => {
        'position': position,
        'rotation': rotation,
        'width': width,
        'height': height,
        'fx': fx,
        'fy': fy,
        'cx': cx,
        'cy': cy,
        'segment': segment,
        'timestampNs': timestampNs,
      };

  factory CapturePose.fromJson(Map<String, dynamic> json) => CapturePose(
        position: _doubles(json['position']),
        rotation: _doubles(json['rotation']),
        width: (json['width'] as num).toInt(),
        height: (json['height'] as num).toInt(),
        fx: (json['fx'] as num).toDouble(),
        fy: (json['fy'] as num).toDouble(),
        cx: (json['cx'] as num).toDouble(),
        cy: (json['cy'] as num).toDouble(),
        segment: (json['segment'] as num?)?.toInt() ?? 0,
        timestampNs: (json['timestampNs'] as num?)?.toInt() ?? 0,
      );

  static List<double> _doubles(dynamic v) =>
      (v as List).map((e) => (e as num).toDouble()).toList();
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/services/pose_math_test.dart`
Expected: PASS (6 tests)

- [ ] **Step 5: Commit**

```bash
git add lib/services/ar_capture/pose_math.dart lib/models/capture_pose.dart test/services/pose_math_test.dart
git commit -m "feat: AR 촬영용 포즈 수학 유틸 + CapturePose 모델"
```

---

### Task 2: 채널 데이터 클래스 + ShotTrigger

**Files:**
- Create: `lib/services/ar_capture/ar_pose_event.dart`
- Create: `lib/services/ar_capture/shot_trigger.dart`
- Test: `test/services/shot_trigger_test.dart`

**Interfaces:**
- Consumes: `distance3`, `quatAngleDeg` (Task 1)
- Produces:
  - `enum ArTracking { tracking, paused, stopped }`
  - `class ArPoseEvent { ArTracking tracking; String failureReason; List<double> position; List<double> rotation; double? lightIntensity; int timestampNs; int segment; bool get isTracking; ArPoseEvent withSegment(int); factory ArPoseEvent.fromMap(Map) }`
  - `class ArCaptureResult { String path; int width, height; double fx, fy, cx, cy; List<double> position, rotation; double sharpness; int timestampNs; int segment; factory fromMap(Map) }`
  - `class ArCaptureException implements Exception { String code; String? message }`
  - `enum CaptureFeedback { initializing, ok, trackingLost, trackingLostLong, tooDark, tooFast, rotatingInPlace, blurry, paused, maxReached }`
  - `class ShotTriggerConfig` (상수는 Global Constraints 값), `class TriggerDecision { bool shoot; CaptureFeedback feedback; }`
  - `class ShotTrigger { TriggerDecision evaluate(ArPoseEvent e); bool get manualAllowed; void recordShot({required List<double> position, required List<double> rotation, required int timestampNs}); void recordRejected(); bool consumeLoopCompleted(); }`

- [ ] **Step 1: Write the failing test**

```dart
// test/services/shot_trigger_test.dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/ar_capture/shot_trigger.dart';

const _sec = 1000000000;

ArPoseEvent ev(
  double tSec, {
  List<double> pos = const [0, 0, 0],
  List<double> rot = const [0, 0, 0, 1],
  bool tracking = true,
  double? light = 0.5,
  int segment = 0,
}) =>
    ArPoseEvent(
      tracking: tracking ? ArTracking.tracking : ArTracking.paused,
      position: pos,
      rotation: rot,
      lightIntensity: light,
      timestampNs: (tSec * _sec).round(),
      segment: segment,
    );

/// Y축 회전 쿼터니언 (도)
List<double> yaw(double deg) {
  final r = deg * math.pi / 180 / 2;
  return [0, math.sin(r), 0, math.cos(r)];
}

void shoot(ShotTrigger t, ArPoseEvent e) {
  final d = t.evaluate(e);
  expect(d.shoot, isTrue, reason: '${e.timestampNs}에서 촬영돼야 함 (${d.feedback})');
  t.recordShot(
      position: e.position, rotation: e.rotation, timestampNs: e.timestampNs);
}

void main() {
  test('ArPoseEvent.fromMap', () {
    final e = ArPoseEvent.fromMap({
      'type': 'pose',
      'tracking': 'tracking',
      'failureReason': 'none',
      'position': [1, 2, 3],
      'rotation': [0, 0, 0, 1],
      'lightIntensity': 0.4,
      'timestampNs': 42,
      'segment': 1,
    });
    expect(e.isTracking, isTrue);
    expect(e.position, [1.0, 2.0, 3.0]);
    expect(e.lightIntensity, 0.4);
    expect(e.segment, 1);
    expect(e.withSegment(5).segment, 5);
  });

  test('첫 샷은 트래킹만 되면 바로 찍는다', () {
    final t = ShotTrigger();
    expect(t.evaluate(ev(0)).shoot, isTrue);
  });

  test('25cm 이동하면 찍고 5cm면 안 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(0.5, pos: [0.05, 0, 0])).shoot, isFalse);
    shoot(t, ev(1.0, pos: [0.26, 0, 0]));
  });

  test('12° 회전하면 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(0.5, rot: yaw(5))).shoot, isFalse);
    shoot(t, ev(1.0, rot: yaw(13)));
  });

  test('최소 간격 0.4초 안에는 안 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    // 0.1초 뒤 0.03m — 속도 0.3m/s라 통과하지만 간격 미달
    expect(t.evaluate(ev(0.1, pos: [0.03, 0, 0])).shoot, isFalse);
  });

  test('트래킹이 끊기면 trackingLost, 10초 넘으면 trackingLostLong', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(1, tracking: false)).feedback,
        CaptureFeedback.trackingLost);
    expect(t.evaluate(ev(11.5, tracking: false)).feedback,
        CaptureFeedback.trackingLostLong);
    expect(t.manualAllowed, isFalse);
  });

  test('어두우면 tooDark, 밝기 null은 통과', () {
    final t = ShotTrigger();
    expect(t.evaluate(ev(0, light: 0.05)).feedback, CaptureFeedback.tooDark);
    expect(t.evaluate(ev(0.5, light: null)).shoot, isTrue);
  });

  test('너무 빠르면 tooFast', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    // 0.1초에 0.2m = 2m/s
    final d = t.evaluate(ev(0.1, pos: [0.2, 0, 0]));
    expect(d.shoot, isFalse);
    expect(d.feedback, CaptureFeedback.tooFast);
    expect(t.manualAllowed, isFalse);
  });

  test('제자리에서 60° 넘게 돌면 rotatingInPlace로 막는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    var shots = 0;
    CaptureFeedback? last;
    // 초당 20°로 5초 회전 (0.1초 간격, 각속도 20°/s < 45°/s)
    for (var i = 1; i <= 50; i++) {
      final e = ev(i * 0.1, rot: yaw(i * 2.0));
      final d = t.evaluate(e);
      last = d.feedback;
      if (d.shoot) {
        shots++;
        t.recordShot(
            position: e.position, rotation: e.rotation, timestampNs: e.timestampNs);
      }
    }
    expect(last, CaptureFeedback.rotatingInPlace);
    expect(shots, lessThanOrEqualTo(5));
    // 옆으로 20cm 걸으면 풀린다
    final d = t.evaluate(ev(5.6, pos: [0.2, 0, 0], rot: yaw(100)));
    expect(d.feedback, isNot(CaptureFeedback.rotatingInPlace));
  });

  test('흐림 탈락 후에는 blurry 피드백, 다음 성공 샷에서 해제', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    t.recordRejected();
    expect(t.evaluate(ev(0.5, pos: [0.01, 0, 0])).feedback,
        CaptureFeedback.blurry);
    shoot(t, ev(1.0, pos: [0.3, 0, 0]));
    expect(t.evaluate(ev(1.5, pos: [0.31, 0, 0])).feedback,
        CaptureFeedback.ok);
  });

  test('3m 이상 돌고 시작점 50cm 안으로 오면 한 바퀴 완료 1회', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    // 1m x 1m 사각형을 0.1m씩, 0.25초 간격(0.4m/s)으로 한 바퀴
    final path = <List<double>>[];
    for (var i = 1; i <= 10; i++) path.add([i * 0.1, 0, 0]);
    for (var i = 1; i <= 10; i++) path.add([1, 0, i * 0.1]);
    for (var i = 9; i >= 0; i--) path.add([i * 0.1, 0, 1]);
    for (var i = 9; i >= 0; i--) path.add([0, 0, i * 0.1]);
    var completed = 0;
    for (var i = 0; i < path.length; i++) {
      final e = ev(0.25 * (i + 1), pos: path[i]);
      final d = t.evaluate(e);
      if (d.shoot) {
        t.recordShot(
            position: e.position, rotation: e.rotation, timestampNs: e.timestampNs);
      }
      if (t.consumeLoopCompleted()) completed++;
    }
    expect(completed, 1);
  });

  test('segment가 바뀌면 월드를 초기화하고 첫 샷처럼 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(1, pos: [0.01, 0, 0], segment: 1)).shoot, isTrue);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/services/shot_trigger_test.dart`
Expected: FAIL (심볼 없음)

- [ ] **Step 3: Write implementation**

```dart
// lib/services/ar_capture/ar_pose_event.dart

enum ArTracking { tracking, paused, stopped }

List<double> _doubles(dynamic v, List<double> fallback) =>
    v is List ? v.map((e) => (e as num).toDouble()).toList() : fallback;

/// 네이티브가 약 10Hz로 보내는 카메라 포즈 이벤트.
/// position/rotation은 ARCore 원본(OpenGL 규약, 미터, [x,y,z,w]).
class ArPoseEvent {
  final ArTracking tracking;
  final String failureReason;
  final List<double> position;
  final List<double> rotation;
  final double? lightIntensity;
  final int timestampNs;
  final int segment;

  const ArPoseEvent({
    required this.tracking,
    this.failureReason = 'none',
    required this.position,
    required this.rotation,
    this.lightIntensity,
    required this.timestampNs,
    this.segment = 0,
  });

  bool get isTracking => tracking == ArTracking.tracking;

  ArPoseEvent withSegment(int value) => ArPoseEvent(
        tracking: tracking,
        failureReason: failureReason,
        position: position,
        rotation: rotation,
        lightIntensity: lightIntensity,
        timestampNs: timestampNs,
        segment: value,
      );

  factory ArPoseEvent.fromMap(Map<dynamic, dynamic> m) => ArPoseEvent(
        tracking: ArTracking.values.firstWhere(
          (t) => t.name == m['tracking'],
          orElse: () => ArTracking.stopped,
        ),
        failureReason: (m['failureReason'] as String?) ?? 'none',
        position: _doubles(m['position'], const [0, 0, 0]),
        rotation: _doubles(m['rotation'], const [0, 0, 0, 1]),
        lightIntensity: (m['lightIntensity'] as num?)?.toDouble(),
        timestampNs: (m['timestampNs'] as num?)?.toInt() ?? 0,
        segment: (m['segment'] as num?)?.toInt() ?? 0,
      );
}

/// `capture` 메서드 반환값.
class ArCaptureResult {
  final String path;
  final int width;
  final int height;
  final double fx;
  final double fy;
  final double cx;
  final double cy;
  final List<double> position;
  final List<double> rotation;
  final double sharpness;
  final int timestampNs;
  final int segment;

  const ArCaptureResult({
    required this.path,
    required this.width,
    required this.height,
    required this.fx,
    required this.fy,
    required this.cx,
    required this.cy,
    required this.position,
    required this.rotation,
    required this.sharpness,
    required this.timestampNs,
    required this.segment,
  });

  factory ArCaptureResult.fromMap(Map<dynamic, dynamic> m) => ArCaptureResult(
        path: m['path'] as String,
        width: (m['width'] as num).toInt(),
        height: (m['height'] as num).toInt(),
        fx: (m['fx'] as num).toDouble(),
        fy: (m['fy'] as num).toDouble(),
        cx: (m['cx'] as num).toDouble(),
        cy: (m['cy'] as num).toDouble(),
        position: _doubles(m['position'], const [0, 0, 0]),
        rotation: _doubles(m['rotation'], const [0, 0, 0, 1]),
        sharpness: (m['sharpness'] as num).toDouble(),
        timestampNs: (m['timestampNs'] as num).toInt(),
        segment: (m['segment'] as num?)?.toInt() ?? 0,
      );
}

class ArCaptureException implements Exception {
  final String code;
  final String? message;
  const ArCaptureException(this.code, [this.message]);
  @override
  String toString() => 'ArCaptureException($code, $message)';
}
```

```dart
// lib/services/ar_capture/shot_trigger.dart
import 'ar_pose_event.dart';
import 'pose_math.dart';

/// 촬영 화면 피드백. 우선순위: trackingLost(Long) > tooDark > tooFast >
/// rotatingInPlace > blurry > ok. paused/maxReached/initializing은 Provider가 쓴다.
enum CaptureFeedback {
  initializing,
  ok,
  trackingLost,
  trackingLostLong,
  tooDark,
  tooFast,
  rotatingInPlace,
  blurry,
  paused,
  maxReached,
}

class ShotTriggerConfig {
  final double triggerDistanceM;
  final double triggerAngleDeg;
  final double maxLinearSpeed;
  final double maxAngularSpeedDeg;
  final int minIntervalNs;
  final double minLight;
  final double inPlaceAngleDeg;
  final double inPlaceMoveM;
  final double loopMinTravelM;
  final double loopRadiusM;
  final int trackingLostLongNs;

  /// 이 값보다 작은 한 스텝 변화는 센서 떨림으로 보고 누적하지 않는다.
  final double jitterAngleDeg;
  final double jitterDistanceM;

  const ShotTriggerConfig({
    this.triggerDistanceM = 0.25,
    this.triggerAngleDeg = 12,
    this.maxLinearSpeed = 0.6,
    this.maxAngularSpeedDeg = 45,
    this.minIntervalNs = 400000000,
    this.minLight = 0.15,
    this.inPlaceAngleDeg = 60,
    this.inPlaceMoveM = 0.15,
    this.loopMinTravelM = 3.0,
    this.loopRadiusM = 0.5,
    this.trackingLostLongNs = 10000000000,
    this.jitterAngleDeg = 0.3,
    this.jitterDistanceM = 0.005,
  });
}

class TriggerDecision {
  final bool shoot;
  final CaptureFeedback feedback;
  const TriggerDecision(this.shoot, this.feedback);
}

class _Shot {
  final List<double> position;
  final List<double> rotation;
  final int timestampNs;
  const _Shot(this.position, this.rotation, this.timestampNs);
}

/// 포즈 이벤트를 받아 "지금 찍을지"와 사용자 피드백을 결정한다.
/// 플랫폼과 무관한 순수 로직 — Android/iOS 공통.
class ShotTrigger {
  ShotTrigger({this.config = const ShotTriggerConfig()});

  final ShotTriggerConfig config;

  ArPoseEvent? _prev;
  _Shot? _lastShot;
  List<double>? _moveAnchor;
  double _rotSinceMove = 0;
  double _travel = 0;
  List<double>? _loopStart;
  bool _loopDone = false;
  bool _loopPending = false;
  bool _lastRejected = false;
  int? _lostSinceNs;
  CaptureFeedback _lastFeedback = CaptureFeedback.initializing;

  static const _blocking = {
    CaptureFeedback.initializing,
    CaptureFeedback.trackingLost,
    CaptureFeedback.trackingLostLong,
    CaptureFeedback.tooDark,
    CaptureFeedback.tooFast,
  };

  /// 수동 셔터 허용 여부 — 트리거 조건은 무시하고 게이트만 본다.
  bool get manualAllowed => !_blocking.contains(_lastFeedback);

  TriggerDecision evaluate(ArPoseEvent e) {
    final d = _evaluate(e);
    _lastFeedback = d.feedback;
    return d;
  }

  TriggerDecision _evaluate(ArPoseEvent e) {
    final prev = _prev;
    _prev = e;
    if (prev != null && prev.segment != e.segment) _resetWorld();
    final p = (prev != null && prev.segment == e.segment && prev.isTracking)
        ? prev
        : null;

    if (!e.isTracking) {
      _lostSinceNs ??= e.timestampNs;
      final long = e.timestampNs - _lostSinceNs! >= config.trackingLostLongNs;
      return TriggerDecision(false,
          long ? CaptureFeedback.trackingLostLong : CaptureFeedback.trackingLost);
    }
    _lostSinceNs = null;

    final light = e.lightIntensity;
    if (light != null && light < config.minLight) {
      return const TriggerDecision(false, CaptureFeedback.tooDark);
    }

    // 이동·회전 누적 (속도 검사보다 먼저 — 빠르게 움직인 구간도 누적)
    var tooFast = false;
    if (p != null) {
      final step = distance3(p.position, e.position);
      final turn = quatAngleDeg(p.rotation, e.rotation);
      if (step >= config.jitterDistanceM) _travel += step;
      if (turn >= config.jitterAngleDeg) _rotSinceMove += turn;
      final dt = (e.timestampNs - p.timestampNs) / 1e9;
      if (dt > 0 && dt <= 1.0) {
        tooFast = step / dt > config.maxLinearSpeed ||
            turn / dt > config.maxAngularSpeedDeg;
      }
    }

    _moveAnchor ??= e.position;
    if (distance3(_moveAnchor!, e.position) >= config.inPlaceMoveM) {
      _moveAnchor = e.position;
      _rotSinceMove = 0;
    }

    final start = _loopStart;
    if (start != null &&
        !_loopDone &&
        _travel >= config.loopMinTravelM &&
        distance3(start, e.position) <= config.loopRadiusM) {
      _loopDone = true;
      _loopPending = true;
    }

    if (tooFast) return const TriggerDecision(false, CaptureFeedback.tooFast);
    if (_rotSinceMove >= config.inPlaceAngleDeg) {
      return const TriggerDecision(false, CaptureFeedback.rotatingInPlace);
    }

    final last = _lastShot;
    // 샷 결정에도 _idle을 쓴다 — 흐림 탈락 직후 재촬영 중에는 흐림 안내를 유지.
    if (last == null) return TriggerDecision(true, _idle);
    if (e.timestampNs - last.timestampNs < config.minIntervalNs) {
      return TriggerDecision(false, _idle);
    }
    final dist = distance3(last.position, e.position);
    final angle = quatAngleDeg(last.rotation, e.rotation);
    if (dist >= config.triggerDistanceM || angle >= config.triggerAngleDeg) {
      return TriggerDecision(true, _idle);
    }
    return TriggerDecision(false, _idle);
  }

  CaptureFeedback get _idle =>
      _lastRejected ? CaptureFeedback.blurry : CaptureFeedback.ok;

  void recordShot({
    required List<double> position,
    required List<double> rotation,
    required int timestampNs,
  }) {
    _lastShot = _Shot(position, rotation, timestampNs);
    _loopStart ??= position;
    _lastRejected = false;
  }

  void recordRejected() => _lastRejected = true;

  /// 한 바퀴 완료를 한 번만 true로 돌려준다.
  bool consumeLoopCompleted() {
    final v = _loopPending;
    _loopPending = false;
    return v;
  }

  void _resetWorld() {
    _lastShot = null;
    _moveAnchor = null;
    _rotSinceMove = 0;
    _travel = 0;
    _loopStart = null;
    _loopDone = false;
    _loopPending = false;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/services/shot_trigger_test.dart`
Expected: PASS (12 tests)

- [ ] **Step 5: Commit**

```bash
git add lib/services/ar_capture/ar_pose_event.dart lib/services/ar_capture/shot_trigger.dart test/services/shot_trigger_test.dart
git commit -m "feat: ARCore 포즈 기반 자동 셔터 판정(ShotTrigger)"
```

---

### Task 3: Photo 포즈 필드 + poses.json 생성

**Files:**
- Modify: `lib/models/photo.dart`
- Create: `lib/core/utils/file_name.dart`
- Create: `lib/services/poses_exporter.dart`
- Test: `test/services/poses_exporter_test.dart`

**Interfaces:**
- Consumes: `CapturePose`, `quatToMatrix`, `glToCvRotation` (Task 1)
- Produces: `Photo({..., CapturePose? pose, double? sharpness})`; `String fileNameOf(String path)`; `class PosesExporter { static Map<String, dynamic>? build(List<Photo> photos); static Future<String?> write(List<Photo> photos, Directory dir); }` — 포즈 있는 사진이 없으면 둘 다 null.

- [ ] **Step 1: Write the failing test**

```dart
// test/services/poses_exporter_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/utils/file_name.dart';
import 'package:gecko/models/capture_pose.dart';
import 'package:gecko/models/photo.dart';
import 'package:gecko/services/poses_exporter.dart';

Photo photo(String name, {CapturePose? pose}) => Photo(
      id: name,
      scanId: 's1',
      filePath: '/data/scans/s1/$name',
      capturedAt: DateTime(2026, 9, 27),
      pose: pose,
      sharpness: pose == null ? null : 120,
    );

const pose = CapturePose(
  position: [1, 2, 3],
  rotation: [0, 0, 0, 1],
  width: 1920,
  height: 1080,
  fx: 1450,
  fy: 1450,
  cx: 960,
  cy: 540,
  segment: 1,
  timestampNs: 99,
);

void main() {
  test('fileNameOf: / 와 \\ 둘 다', () {
    expect(fileNameOf('/a/b/photo_001.jpg'), 'photo_001.jpg');
    expect(fileNameOf(r'C:\a\photo_002.jpg'), 'photo_002.jpg');
  });

  test('옛 Photo JSON(포즈 없음)도 로드된다', () {
    final old = {
      'id': 'p1',
      'scanId': 's1',
      'filePath': '/x/photo_001.jpg',
      'capturedAt': '2026-06-01T00:00:00.000',
    };
    final p = Photo.fromJson(old);
    expect(p.pose, isNull);
    expect(p.sharpness, isNull);
    expect(p.toJson().containsKey('pose'), isFalse);
  });

  test('Photo JSON 왕복(포즈 포함)', () {
    final back = Photo.fromJson(
        jsonDecode(jsonEncode(photo('photo_001.jpg', pose: pose).toJson()))
            as Map<String, dynamic>);
    expect(back.pose!.fx, 1450);
    expect(back.sharpness, 120);
  });

  test('포즈 없는 사진만 있으면 null', () {
    expect(PosesExporter.build([photo('photo_001.jpg')]), isNull);
  });

  test('frames: 포즈 있는 사진만, cameras.json 키 + OpenCV 회전', () {
    final m = PosesExporter.build([
      photo('photo_001.jpg', pose: pose),
      photo('photo_002.jpg'),
      photo('photo_003.jpg', pose: pose),
    ])!;
    expect(m['version'], 1);
    expect(m['source'], 'arcore');
    expect(m['convention'], 'opencv_c2w');
    expect(m['units'], 'meters');
    final frames = m['frames'] as List;
    expect(frames.length, 2);
    final f = frames[1] as Map<String, dynamic>;
    expect(f['id'], 1);
    expect(f['file_name'], 'photo_003.jpg');
    expect(f['width'], 1920);
    expect(f['position'], [1.0, 2.0, 3.0]);
    // 항등 회전 → diag(1, -1, -1)
    expect((f['rotation'] as List)[1][1], -1.0);
    expect((f['rotation'] as List)[2][2], -1.0);
    expect(f['fx'], 1450.0);
    expect(f['segment'], 1);
    expect(f['timestamp_ns'], 99);
  });

  test('write: 파일을 만들고 경로를 돌려준다', () async {
    final dir = await Directory.systemTemp.createTemp('poses');
    addTearDown(() => dir.delete(recursive: true));
    final path =
        await PosesExporter.write([photo('photo_001.jpg', pose: pose)], dir);
    expect(path, '${dir.path}/poses.json');
    final json = jsonDecode(await File(path!).readAsString());
    expect((json['frames'] as List).length, 1);
    expect(await PosesExporter.write([photo('photo_001.jpg')], dir), isNull);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/services/poses_exporter_test.dart`
Expected: FAIL

- [ ] **Step 3: Write implementation**

`lib/models/photo.dart` 전체를 교체:

```dart
import 'capture_pose.dart';

class Photo {
  final String id;
  final String scanId;
  final String filePath;
  final DateTime capturedAt;

  /// AR 촬영일 때만 존재. 옛 데이터·영상 프레임은 null.
  final CapturePose? pose;

  /// 촬영 직후 계산한 선명도(라플라시안 분산). AR 촬영일 때만 존재.
  final double? sharpness;

  Photo({
    required this.id,
    required this.scanId,
    required this.filePath,
    required this.capturedAt,
    this.pose,
    this.sharpness,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'scanId': scanId,
        'filePath': filePath,
        'capturedAt': capturedAt.toIso8601String(),
        if (pose != null) 'pose': pose!.toJson(),
        if (sharpness != null) 'sharpness': sharpness,
      };

  factory Photo.fromJson(Map<String, dynamic> json) => Photo(
        id: json['id'] as String,
        scanId: json['scanId'] as String,
        filePath: json['filePath'] as String,
        capturedAt: DateTime.parse(json['capturedAt'] as String),
        pose: json['pose'] is Map
            ? CapturePose.fromJson(
                Map<String, dynamic>.from(json['pose'] as Map))
            : null,
        sharpness: (json['sharpness'] as num?)?.toDouble(),
      );
}
```

```dart
// lib/core/utils/file_name.dart

/// 경로에서 파일명만 꺼낸다. '/'와 '\' 모두 지원.
String fileNameOf(String path) => path.split(RegExp(r'[\\/]')).last;
```

```dart
// lib/services/poses_exporter.dart
import 'dart:convert';
import 'dart:io';

import '../core/utils/file_name.dart';
import '../models/photo.dart';
import 'ar_capture/pose_math.dart';

/// 사진 포즈를 서버용 poses.json으로 만든다.
/// frame 항목은 서버 cameras.json과 같은 키 + segment, timestamp_ns.
/// 회전은 OpenCV camera-to-world로 한 번만 변환한다(서버는 변환 없이 사용).
class PosesExporter {
  static const fileName = 'poses.json';

  static Map<String, dynamic>? build(List<Photo> photos) {
    final posed = photos.where((p) => p.pose != null).toList();
    if (posed.isEmpty) return null;
    return {
      'version': 1,
      'source': 'arcore',
      'convention': 'opencv_c2w',
      'units': 'meters',
      'frames': [
        for (var i = 0; i < posed.length; i++)
          {
            'id': i,
            'file_name': fileNameOf(posed[i].filePath),
            'width': posed[i].pose!.width,
            'height': posed[i].pose!.height,
            'position': posed[i].pose!.position,
            'rotation': glToCvRotation(quatToMatrix(posed[i].pose!.rotation)),
            'fx': posed[i].pose!.fx,
            'fy': posed[i].pose!.fy,
            'cx': posed[i].pose!.cx,
            'cy': posed[i].pose!.cy,
            'segment': posed[i].pose!.segment,
            'timestamp_ns': posed[i].pose!.timestampNs,
          },
      ],
    };
  }

  /// [dir]/poses.json에 쓰고 경로를 돌려준다. 포즈가 없으면 null.
  static Future<String?> write(List<Photo> photos, Directory dir) async {
    final data = build(photos);
    if (data == null) return null;
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(jsonEncode(data));
    return file.path;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/services/poses_exporter_test.dart`
Expected: PASS (6 tests)

- [ ] **Step 5: Commit**

```bash
git add lib/models/photo.dart lib/core/utils/file_name.dart lib/services/poses_exporter.dart test/services/poses_exporter_test.dart
git commit -m "feat: 사진 포즈 필드 + poses.json 생성기"
```

---

### Task 4: Dart 채널 래퍼

**Files:**
- Create: `lib/services/ar_capture/ar_capture_channel.dart`

**Interfaces:**
- Consumes: `ArPoseEvent`, `ArCaptureResult`, `ArCaptureException` (Task 2)
- Produces:
  - `enum ArAvailability { supported, needsInstall, unsupported, checking }`
  - `abstract class ArCaptureApi { Future<ArAvailability> checkAvailability(); Future<bool> requestInstall(); Future<ArCaptureResult> capture(String path); Stream<ArPoseEvent> get poseEvents; Stream<String> get sessionErrors; }`
  - `class MethodChannelArCaptureApi implements ArCaptureApi`

이 파일은 플랫폼 채널 얇은 래퍼라 단독 테스트 대신 Task 6의 가짜 구현과 Task 10의 실기기 검증으로 확인한다.

- [ ] **Step 1: Write implementation**

```dart
// lib/services/ar_capture/ar_capture_channel.dart
import 'package:flutter/services.dart';

import 'ar_pose_event.dart';

enum ArAvailability { supported, needsInstall, unsupported, checking }

/// 네이티브 AR 촬영 계약. Android(ARCore)·iOS(ARKit) 공통.
/// 테스트에서는 가짜 구현을 주입한다.
abstract class ArCaptureApi {
  Future<ArAvailability> checkAvailability();

  /// 설치가 끝나 바로 쓸 수 있으면 true. 설치 화면으로 넘어갔으면 false.
  Future<bool> requestInstall();

  /// 다음 프레임을 [path]에 JPEG로 저장. 실패 시 [ArCaptureException].
  Future<ArCaptureResult> capture(String path);

  Stream<ArPoseEvent> get poseEvents;

  /// 세션 시작 실패 등 치명적 오류 메시지.
  Stream<String> get sessionErrors;
}

class MethodChannelArCaptureApi implements ArCaptureApi {
  static const _method = MethodChannel('gecko/ar_capture');
  static const _events = EventChannel('gecko/ar_capture/events');

  Stream<dynamic>? _raw;
  Stream<dynamic> get _rawEvents => _raw ??= _events.receiveBroadcastStream();

  @override
  Future<ArAvailability> checkAvailability() async {
    try {
      final s = await _method.invokeMethod<String>('checkAvailability');
      switch (s) {
        case 'supported':
          return ArAvailability.supported;
        case 'needsInstall':
          return ArAvailability.needsInstall;
        case 'checking':
          return ArAvailability.checking;
        default:
          return ArAvailability.unsupported;
      }
    } on MissingPluginException {
      // iOS 등 아직 구현 안 된 플랫폼
      return ArAvailability.unsupported;
    }
  }

  @override
  Future<bool> requestInstall() async {
    final s = await _method.invokeMethod<String>('requestInstall');
    return s == 'installed';
  }

  @override
  Future<ArCaptureResult> capture(String path) async {
    try {
      final m = await _method
          .invokeMapMethod<String, dynamic>('capture', {'path': path});
      if (m == null) throw const ArCaptureException('NO_IMAGE');
      return ArCaptureResult.fromMap(m);
    } on PlatformException catch (e) {
      throw ArCaptureException(e.code, e.message);
    }
  }

  @override
  Stream<ArPoseEvent> get poseEvents => _rawEvents
      .where((e) => e is Map && e['type'] == 'pose')
      .map((e) => ArPoseEvent.fromMap(e as Map));

  @override
  Stream<String> get sessionErrors => _rawEvents
      .where((e) => e is Map && e['type'] == 'error')
      .map((e) => ((e as Map)['message'] ?? e['code'] ?? '알 수 없는 오류')
          .toString());
}
```

- [ ] **Step 2: Analyze**

Run: `flutter analyze lib/services/ar_capture/`
Expected: No issues found

- [ ] **Step 3: Commit**

```bash
git add lib/services/ar_capture/ar_capture_channel.dart
git commit -m "feat: AR 촬영 플랫폼 채널 래퍼(ArCaptureApi)"
```

---

### Task 5: Android 네이티브 (ARCore 세션·프리뷰·프레임 저장)

**Files:**
- Modify: `android/app/build.gradle.kts` (dependencies)
- Modify: `android/app/src/main/AndroidManifest.xml` (meta-data)
- Modify: `android/app/src/main/kotlin/com/gecko/scan/MainActivity.kt`
- Create: `android/app/src/main/kotlin/com/gecko/scan/arcapture/ArCapturePlugin.kt`
- Create: `android/app/src/main/kotlin/com/gecko/scan/arcapture/ArCaptureView.kt`
- Create: `android/app/src/main/kotlin/com/gecko/scan/arcapture/BackgroundRenderer.kt`
- Create: `android/app/src/main/kotlin/com/gecko/scan/arcapture/FrameGrabber.kt`

**Interfaces:**
- Produces (spec §4.1 계약 그대로): viewType `gecko/ar_capture_view`; MethodChannel `gecko/ar_capture` 메서드 `checkAvailability` → `"supported"|"needsInstall"|"checking"|"unsupported"`, `requestInstall` → `"installed"|"requested"|"failed"`, `capture({path})` → map(`path,width,height,fx,fy,cx,cy,position[3],rotation[4],sharpness,timestampNs,segment`) 또는 에러 코드 `BAD_ARGS|NO_VIEW|BUSY|NOT_TRACKING|NO_IMAGE|WRITE_FAILED|DISPOSED`; EventChannel `gecko/ar_capture/events` → `{type:"pose",...}` 약 10Hz, `{type:"error", code, message}`.

- [ ] **Step 1: Gradle 의존성 + 매니페스트**

`android/app/build.gradle.kts`의 `dependencies` 블록을 교체:

```kotlin
dependencies {
    implementation(project(":unityLibrary"))
    // ARCore — 사진 모드 포즈 기반 자동 촬영 (AR Optional)
    implementation("com.google.ar:core:1.56.0")
}
```

`android/app/src/main/AndroidManifest.xml`에서 `<meta-data android:name="flutterEmbedding" android:value="2" />` 바로 아래에 추가:

```xml
        <!-- ARCore: AR Optional. 미지원 기기도 설치 가능, 사진 촬영만 차단. -->
        <meta-data android:name="com.google.ar.core" android:value="optional" />
```

- [ ] **Step 2: FrameGrabber.kt**

```kotlin
package com.gecko.scan.arcapture

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.Image
import java.io.File
import java.io.FileOutputStream

/** ARCore CPU 이미지(YUV_420_888)를 복사해 둔 NV21 버퍼. Image를 빨리 닫기 위해 복사한다. */
class YuvFrame(val width: Int, val height: Int, val nv21: ByteArray)

class FrameGrabber {

    /** YUV_420_888 → NV21 (행/픽셀 stride 처리). 호출 후 image는 호출자가 닫는다. */
    fun copyYuv(image: Image): YuvFrame {
        val w = image.width
        val h = image.height
        val out = ByteArray(w * h * 3 / 2)
        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]

        val yBuf = yPlane.buffer
        val yRowStride = yPlane.rowStride
        val yPixelStride = yPlane.pixelStride
        var pos = 0
        if (yPixelStride == 1 && yRowStride == w) {
            yBuf.position(0)
            yBuf.get(out, 0, w * h)
            pos = w * h
        } else {
            for (r in 0 until h) {
                val rowStart = r * yRowStride
                for (c in 0 until w) {
                    out[pos++] = yBuf.get(rowStart + c * yPixelStride)
                }
            }
        }

        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer
        val uvRowStride = vPlane.rowStride
        val uvPixelStride = vPlane.pixelStride
        for (r in 0 until h / 2) {
            val rowStart = r * uvRowStride
            for (c in 0 until w / 2) {
                val idx = rowStart + c * uvPixelStride
                out[pos++] = vBuf.get(idx)
                out[pos++] = uBuf.get(idx)
            }
        }
        return YuvFrame(w, h, out)
    }

    /** 휘도 라플라시안 분산(2픽셀 간격 샘플). 클수록 선명. */
    fun sharpness(f: YuvFrame): Double {
        val w = f.width
        val h = f.height
        val y = f.nv21
        var sum = 0.0
        var sumSq = 0.0
        var n = 0
        var r = 2
        while (r < h - 2) {
            var c = 2
            while (c < w - 2) {
                val i = r * w + c
                val lap = (y[i - w].toInt() and 0xFF) +
                    (y[i + w].toInt() and 0xFF) +
                    (y[i - 1].toInt() and 0xFF) +
                    (y[i + 1].toInt() and 0xFF) -
                    4 * (y[i].toInt() and 0xFF)
                sum += lap
                sumSq += lap.toDouble() * lap
                n++
                c += 2
            }
            r += 2
        }
        if (n == 0) return 0.0
        val mean = sum / n
        return sumSq / n - mean * mean
    }

    /** 센서 방향 그대로 JPEG 저장. 임시 파일에 쓴 뒤 이름을 바꿔 반쯤 쓴 파일이 남지 않게 한다. */
    fun writeJpeg(f: YuvFrame, path: String, quality: Int) {
        val target = File(path)
        target.parentFile?.mkdirs()
        val tmp = File("$path.tmp")
        FileOutputStream(tmp).use { out ->
            val ok = YuvImage(f.nv21, ImageFormat.NV21, f.width, f.height, null)
                .compressToJpeg(Rect(0, 0, f.width, f.height), quality, out)
            if (!ok) throw IllegalStateException("JPEG 인코딩 실패")
        }
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) throw IllegalStateException("파일 이름 변경 실패: $path")
    }
}
```

- [ ] **Step 3: BackgroundRenderer.kt**

```kotlin
package com.gecko.scan.arcapture

import android.opengl.GLES11Ext
import android.opengl.GLES20
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Frame
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/** ARCore 카메라 외부 텍스처를 전체 화면 쿼드로 그린다 (ARCore 샘플 축약판). */
class BackgroundRenderer {
    var textureId = -1
        private set

    private var program = 0
    private var positionAttrib = 0
    private var texCoordAttrib = 0
    private var textureUniform = 0

    private val quadCoords: FloatBuffer =
        floatBuffer(floatArrayOf(-1f, -1f, +1f, -1f, -1f, +1f, +1f, +1f))
    private val quadTexCoords: FloatBuffer = floatBuffer(FloatArray(8))

    fun createOnGlThread() {
        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        textureId = textures[0]
        val target = GLES11Ext.GL_TEXTURE_EXTERNAL_OES
        GLES20.glBindTexture(target, textureId)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)

        val vs = compile(GLES20.GL_VERTEX_SHADER, VERTEX_SHADER)
        val fs = compile(GLES20.GL_FRAGMENT_SHADER, FRAGMENT_SHADER)
        program = GLES20.glCreateProgram()
        GLES20.glAttachShader(program, vs)
        GLES20.glAttachShader(program, fs)
        GLES20.glLinkProgram(program)
        val linked = IntArray(1)
        GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, linked, 0)
        if (linked[0] == 0) {
            throw RuntimeException("셰이더 링크 실패: " + GLES20.glGetProgramInfoLog(program))
        }
        positionAttrib = GLES20.glGetAttribLocation(program, "a_Position")
        texCoordAttrib = GLES20.glGetAttribLocation(program, "a_TexCoord")
        textureUniform = GLES20.glGetUniformLocation(program, "u_Texture")
    }

    fun draw(frame: Frame) {
        if (frame.hasDisplayGeometryChanged()) {
            quadCoords.position(0)
            quadTexCoords.position(0)
            frame.transformCoordinates2d(
                Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, quadCoords,
                Coordinates2d.TEXTURE_NORMALIZED, quadTexCoords,
            )
        }
        if (frame.timestamp == 0L) return

        quadCoords.position(0)
        quadTexCoords.position(0)
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glUseProgram(program)
        GLES20.glUniform1i(textureUniform, 0)
        GLES20.glVertexAttribPointer(positionAttrib, 2, GLES20.GL_FLOAT, false, 0, quadCoords)
        GLES20.glVertexAttribPointer(texCoordAttrib, 2, GLES20.GL_FLOAT, false, 0, quadTexCoords)
        GLES20.glEnableVertexAttribArray(positionAttrib)
        GLES20.glEnableVertexAttribArray(texCoordAttrib)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(positionAttrib)
        GLES20.glDisableVertexAttribArray(texCoordAttrib)
        GLES20.glDepthMask(true)
        GLES20.glEnable(GLES20.GL_DEPTH_TEST)
    }

    private fun compile(type: Int, source: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, source)
        GLES20.glCompileShader(shader)
        val status = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0)
        if (status[0] == 0) {
            val log = GLES20.glGetShaderInfoLog(shader)
            GLES20.glDeleteShader(shader)
            throw RuntimeException("셰이더 컴파일 실패: $log")
        }
        return shader
    }

    companion object {
        private const val VERTEX_SHADER = """
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_TexCoord;
            void main() {
              gl_Position = a_Position;
              v_TexCoord = a_TexCoord;
            }
        """

        private const val FRAGMENT_SHADER = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 v_TexCoord;
            uniform samplerExternalOES u_Texture;
            void main() {
              gl_FragColor = texture2D(u_Texture, v_TexCoord);
            }
        """

        private fun floatBuffer(values: FloatArray): FloatBuffer =
            ByteBuffer.allocateDirect(values.size * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
                .apply {
                    put(values)
                    position(0)
                }
    }
}
```

주의: 프래그먼트 셰이더의 `#extension` 줄은 소스 첫 비공백 줄이어야 한다. Kotlin raw string 앞 공백은 GLSL에서 허용된다. 컴파일 실패가 나면 `.trimIndent()`를 붙인다.

- [ ] **Step 4: ArCaptureView.kt**

```kotlin
package com.gecko.scan.arcapture

import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.google.ar.core.Camera
import com.google.ar.core.CameraConfig
import com.google.ar.core.CameraConfigFilter
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.LightEstimate
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.NotYetAvailableException
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicReference
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

/**
 * ARCore 세션 + 카메라 프리뷰 PlatformView.
 * - 액티비티 수명주기를 직접 관찰해 세션을 pause/resume 한다.
 * - resume 될 때마다 segment를 올린다(월드 원점이 바뀔 수 있음).
 * - 포즈는 약 10Hz로 EventChannel에 보낸다.
 * - capture 요청은 다음 GL 프레임에서 처리한다(포즈·이미지 같은 프레임).
 */
class ArCaptureView(
    private val activity: FlutterFragmentActivity,
    private val plugin: ArCapturePlugin,
) : PlatformView, GLSurfaceView.Renderer, DefaultLifecycleObserver {

    private data class CaptureRequest(val path: String, val result: MethodChannel.Result)

    private val surfaceView = GLSurfaceView(activity).apply {
        preserveEGLContextOnPause = true
        setEGLContextClientVersion(2)
        setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        setRenderer(this@ArCaptureView)
        renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
    }
    private val background = BackgroundRenderer()
    private val grabber = FrameGrabber()
    private val io = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingCapture = AtomicReference<CaptureRequest?>(null)

    @Volatile private var session: Session? = null
    @Volatile private var segment = 0
    private var textureBound = false
    private var viewportChanged = false
    private var viewWidth = 0
    private var viewHeight = 0
    private var resumedOnce = false
    private var lastEventNs = 0L
    private var disposed = false

    init {
        // 이미 RESUMED 상태면 addObserver가 즉시 onResume을 불러 세션을 시작한다.
        activity.lifecycle.addObserver(this)
    }

    override fun getView(): View = surfaceView

    override fun dispose() {
        if (disposed) return
        disposed = true
        activity.lifecycle.removeObserver(this)
        surfaceView.onPause()
        session?.pause()
        session?.close()
        session = null
        io.shutdown()
        pendingCapture.getAndSet(null)?.result?.error("DISPOSED", "촬영 화면이 닫혔습니다", null)
        plugin.onViewDisposed(this)
    }

    // ── 수명주기 ─────────────────────────────────────────────
    override fun onResume(owner: LifecycleOwner) = resumeSession()

    override fun onPause(owner: LifecycleOwner) = pauseSession()

    private fun resumeSession() {
        if (disposed) return
        try {
            val s = session ?: Session(activity).also {
                configure(it)
                session = it
            }
            s.resume()
            if (resumedOnce) segment += 1
            resumedOnce = true
            surfaceView.onResume()
        } catch (e: Exception) {
            plugin.sendEvent(
                mapOf(
                    "type" to "error",
                    "code" to "SESSION_FAILED",
                    "message" to (e.message ?: e.javaClass.simpleName),
                ),
            )
        }
    }

    private fun pauseSession() {
        if (disposed) return
        surfaceView.onPause()
        session?.pause()
    }

    private fun configure(s: Session) {
        val filter = CameraConfigFilter(s).setFacingDirection(CameraConfig.FacingDirection.BACK)
        s.getSupportedCameraConfigs(filter)
            .maxByOrNull { it.imageSize.width.toLong() * it.imageSize.height }
            ?.let { s.cameraConfig = it }
        val config = Config(s).apply {
            focusMode = Config.FocusMode.AUTO
            updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
            lightEstimationMode = Config.LightEstimationMode.AMBIENT_INTENSITY
            planeFindingMode = Config.PlaneFindingMode.DISABLED
        }
        s.configure(config)
    }

    // ── GL 렌더 루프 ─────────────────────────────────────────
    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        background.createOnGlThread()
        textureBound = false
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        GLES20.glViewport(0, 0, width, height)
        viewWidth = width
        viewHeight = height
        viewportChanged = true
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        val s = session ?: return
        if (!textureBound) {
            s.setCameraTextureName(background.textureId)
            textureBound = true
        }
        if (viewportChanged) {
            @Suppress("DEPRECATION")
            val rotation = activity.windowManager.defaultDisplay.rotation
            s.setDisplayGeometry(rotation, viewWidth, viewHeight)
            viewportChanged = false
        }
        val frame = try {
            s.update()
        } catch (e: Exception) {
            return
        }
        background.draw(frame)
        val camera = frame.camera
        handleCapture(frame, camera)
        maybeSendPose(frame, camera)
    }

    // ── 포즈 이벤트 ─────────────────────────────────────────
    private fun maybeSendPose(frame: Frame, camera: Camera) {
        val ts = frame.timestamp
        if (ts - lastEventNs < 100_000_000L) return
        lastEventNs = ts
        val pose = camera.pose
        val q = FloatArray(4)
        pose.getRotationQuaternion(q, 0)
        val light = frame.lightEstimate
        plugin.sendEvent(
            mapOf(
                "type" to "pose",
                "tracking" to trackingName(camera.trackingState),
                "failureReason" to failureName(camera.trackingFailureReason),
                "position" to listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble()),
                "rotation" to q.map { it.toDouble() },
                "lightIntensity" to
                    if (light.state == LightEstimate.State.VALID) light.pixelIntensity.toDouble() else null,
                "timestampNs" to ts,
                "segment" to segment,
            ),
        )
    }

    private fun trackingName(s: TrackingState): String = when (s) {
        TrackingState.TRACKING -> "tracking"
        TrackingState.PAUSED -> "paused"
        TrackingState.STOPPED -> "stopped"
    }

    private fun failureName(r: TrackingFailureReason): String = when (r) {
        TrackingFailureReason.NONE -> "none"
        TrackingFailureReason.BAD_STATE -> "badState"
        TrackingFailureReason.INSUFFICIENT_LIGHT -> "insufficientLight"
        TrackingFailureReason.EXCESSIVE_MOTION -> "excessiveMotion"
        TrackingFailureReason.INSUFFICIENT_FEATURES -> "insufficientFeatures"
        TrackingFailureReason.CAMERA_UNAVAILABLE -> "cameraUnavailable"
        else -> "none"
    }

    // ── 촬영 ─────────────────────────────────────────────────
    fun requestCapture(path: String, result: MethodChannel.Result) {
        if (!pendingCapture.compareAndSet(null, CaptureRequest(path, result))) {
            result.error("BUSY", "이전 촬영을 처리 중입니다", null)
        }
    }

    private fun handleCapture(frame: Frame, camera: Camera) {
        val req = pendingCapture.getAndSet(null) ?: return
        if (camera.trackingState != TrackingState.TRACKING) {
            reply { req.result.error("NOT_TRACKING", "트래킹 중이 아닙니다", null) }
            return
        }
        val yuv: YuvFrame = try {
            val image = frame.acquireCameraImage()
            try {
                grabber.copyYuv(image)
            } finally {
                image.close()
            }
        } catch (e: NotYetAvailableException) {
            reply { req.result.error("NO_IMAGE", "카메라 이미지가 아직 없습니다", null) }
            return
        } catch (e: Exception) {
            reply { req.result.error("NO_IMAGE", e.message, null) }
            return
        }

        val intrinsics = camera.imageIntrinsics
        val focal = intrinsics.focalLength
        val principal = intrinsics.principalPoint
        val pose = camera.pose
        val q = FloatArray(4)
        pose.getRotationQuaternion(q, 0)
        val position = listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble())
        val rotation = q.map { it.toDouble() }
        val ts = frame.timestamp
        val seg = segment

        try {
            io.execute {
                try {
                    val sharpness = grabber.sharpness(yuv)
                    grabber.writeJpeg(yuv, req.path, 92)
                    val map = mapOf(
                        "path" to req.path,
                        "width" to yuv.width,
                        "height" to yuv.height,
                        "fx" to focal[0].toDouble(),
                        "fy" to focal[1].toDouble(),
                        "cx" to principal[0].toDouble(),
                        "cy" to principal[1].toDouble(),
                        "position" to position,
                        "rotation" to rotation,
                        "sharpness" to sharpness,
                        "timestampNs" to ts,
                        "segment" to seg,
                    )
                    reply { req.result.success(map) }
                } catch (e: Exception) {
                    reply { req.result.error("WRITE_FAILED", e.message, null) }
                }
            }
        } catch (e: RejectedExecutionException) {
            reply { req.result.error("DISPOSED", "촬영 화면이 닫혔습니다", null) }
        }
    }

    private fun reply(block: () -> Unit) {
        mainHandler.post(block)
    }
}
```

- [ ] **Step 5: ArCapturePlugin.kt**

```kotlin
package com.gecko.scan.arcapture

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.ar.core.ArCoreApk
import com.google.ar.core.exceptions.UnavailableException
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** AR 촬영 채널 등록 + PlatformView 팩토리. MainActivity에서 한 번 생성한다. */
class ArCapturePlugin(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val VIEW_TYPE = "gecko/ar_capture_view"
        private const val METHOD_CHANNEL = "gecko/ar_capture"
        private const val EVENT_CHANNEL = "gecko/ar_capture/events"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var activeView: ArCaptureView? = null

    init {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    val viewFactory: PlatformViewFactory =
        object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                val view = ArCaptureView(activity, this@ArCapturePlugin)
                activeView = view
                return view
            }
        }

    fun onViewDisposed(view: ArCaptureView) {
        if (activeView === view) activeView = null
    }

    fun sendEvent(event: Map<String, Any?>) {
        mainHandler.post { eventSink?.success(event) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkAvailability" -> result.success(availability())
            "requestInstall" -> result.success(requestInstall())
            "capture" -> {
                val path = call.argument<String>("path")
                val view = activeView
                when {
                    path == null -> result.error("BAD_ARGS", "path가 없습니다", null)
                    view == null -> result.error("NO_VIEW", "촬영 화면이 준비되지 않았습니다", null)
                    else -> view.requestCapture(path, result)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun availability(): String {
        val a = ArCoreApk.getInstance().checkAvailability(activity)
        return when {
            a == ArCoreApk.Availability.SUPPORTED_INSTALLED -> "supported"
            a == ArCoreApk.Availability.SUPPORTED_APK_TOO_OLD ||
                a == ArCoreApk.Availability.SUPPORTED_NOT_INSTALLED -> "needsInstall"
            a.isTransient -> "checking"
            else -> "unsupported"
        }
    }

    private fun requestInstall(): String = try {
        when (ArCoreApk.getInstance().requestInstall(activity, true)) {
            ArCoreApk.InstallStatus.INSTALLED -> "installed"
            ArCoreApk.InstallStatus.INSTALL_REQUESTED -> "requested"
            else -> "failed"
        }
    } catch (e: UnavailableException) {
        "failed"
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}
```

- [ ] **Step 6: MainActivity 등록**

`MainActivity.kt`의 `configureFlutterEngine` 안, `super.configureFlutterEngine(flutterEngine)` 바로 다음 줄에 추가하고 import를 붙인다. Unity MethodChannel은 그대로 둔다(CLAUDE.md).

```kotlin
import com.gecko.scan.arcapture.ArCapturePlugin
```

```kotlin
        val arCapture = ArCapturePlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        flutterEngine.platformViewsController.registry
            .registerViewFactory(ArCapturePlugin.VIEW_TYPE, arCapture.viewFactory)
```

- [ ] **Step 7: Kotlin 컴파일 확인**

Run (Git Bash, 메모리 절약을 위해 데몬 없이):
```bash
cd android && ./gradlew :app:compileDebugKotlin --no-daemon -q
```
Expected: 에러 없이 종료. `Unresolved reference: DefaultLifecycleObserver`가 나오면 `build.gradle.kts` dependencies에 `implementation("androidx.lifecycle:lifecycle-common:2.8.7")`을 추가하고 다시 실행한다.

- [ ] **Step 8: Commit**

```bash
git add android/app/build.gradle.kts android/app/src/main/AndroidManifest.xml android/app/src/main/kotlin/com/gecko/scan/MainActivity.kt android/app/src/main/kotlin/com/gecko/scan/arcapture/
git commit -m "feat: ARCore 촬영 네이티브 뷰·채널 (프리뷰, 포즈 스트림, 프레임 JPEG 저장)"
```

---

### Task 6: ArCaptureProvider

**Files:**
- Modify: `lib/services/local_storage_service.dart` (AR 안내 표시 여부)
- Create: `lib/features/capture/ar_capture_provider.dart`
- Test: `test/features/ar_capture_provider_test.dart`

**Interfaces:**
- Consumes: `ArCaptureApi`, `ArAvailability` (Task 4), `ArPoseEvent`, `ArCaptureException` (Task 2), `ShotTrigger`, `CaptureFeedback` (Task 2), `CapturePose` (Task 1), `Photo` (Task 3), `forwardXZ` (Task 1), `LocalStorageService.loadPhotos/savePhotos/getScanDirectory`
- Produces:
  - `LocalStorageService.isArIntroSeen()`, `setArIntroSeen()`
  - `enum ArCapturePhase { checking, needsInstall, unsupported, permissionDenied, initializing, capturing, error }`
  - `class ArCaptureProvider extends ChangeNotifier` — 생성자 `({ArCaptureApi? api, LocalStorageService? storage, ShotTrigger? trigger, double minSharpness = 60})`; 상수 `minPhotos=30, recommendedPhotos=80, maxPhotos=200`; getter `phase, feedback, isPaused, photos, photoCount, canFinish, hasReachedMax, errorMessage, shotFlashTick, showLoopHint, trajectoryXZ (List<List<double>>), currentXZ (List<double>?), headingXZ (List<double>?)`; 메서드 `Future<void> start(String scanId)`, `Future<void> requestInstall()`, `void markPermissionDenied()`, `Future<void> manualCapture()`, `void togglePause()`.

- [ ] **Step 1: LocalStorageService에 안내 플래그 추가**

`static const _onboardingSeenKey = 'onboarding_seen';` 다음 줄에 추가:

```dart
  static const _arIntroSeenKey = 'ar_capture_intro_seen';
```

`setOnboardingSeen()` 메서드 바로 다음에 추가:

```dart
  Future<bool> isArIntroSeen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_arIntroSeenKey) ?? false;
  }

  Future<void> setArIntroSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_arIntroSeenKey, true);
  }
```

- [ ] **Step 2: Write the failing test**

```dart
// test/features/ar_capture_provider_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/capture/ar_capture_provider.dart';
import 'package:gecko/models/capture_pose.dart';
import 'package:gecko/models/photo.dart';
import 'package:gecko/services/ar_capture/ar_capture_channel.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/ar_capture/shot_trigger.dart';
import 'package:gecko/services/local_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestStorage extends LocalStorageService {
  TestStorage(this.root);
  final Directory root;
  @override
  Future<Directory> getScanDirectory(String scanId) async =>
      Directory('${root.path}/$scanId');
}

class FakeArApi implements ArCaptureApi {
  ArAvailability availability = ArAvailability.supported;
  double sharpness = 150;
  String? errorCode;
  final poses = StreamController<ArPoseEvent>.broadcast();
  final errors = StreamController<String>.broadcast();
  final capturedPaths = <String>[];
  ArPoseEvent? current;

  @override
  Future<ArAvailability> checkAvailability() async => availability;
  @override
  Future<bool> requestInstall() async => true;
  @override
  Stream<ArPoseEvent> get poseEvents => poses.stream;
  @override
  Stream<String> get sessionErrors => errors.stream;

  @override
  Future<ArCaptureResult> capture(String path) async {
    if (errorCode != null) throw ArCaptureException(errorCode!);
    capturedPaths.add(path);
    await File(path).create(recursive: true);
    final e = current!;
    return ArCaptureResult(
      path: path,
      width: 1920,
      height: 1080,
      fx: 1450,
      fy: 1450,
      cx: 960,
      cy: 540,
      position: e.position,
      rotation: e.rotation,
      sharpness: sharpness,
      timestampNs: e.timestampNs,
      segment: e.segment,
    );
  }

  Future<void> emit(double tSec,
      {List<double> pos = const [0, 0, 0], bool tracking = true}) async {
    current = ArPoseEvent(
      tracking: tracking ? ArTracking.tracking : ArTracking.paused,
      position: pos,
      rotation: const [0, 0, 0, 1],
      lightIntensity: 0.5,
      timestampNs: (tSec * 1e9).round(),
    );
    poses.add(current!);
    await pumpEventQueue();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late TestStorage storage;
  late FakeArApi api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('arcap');
    storage = TestStorage(root);
    api = FakeArApi();
  });
  tearDown(() => root.delete(recursive: true));

  ArCaptureProvider make() =>
      ArCaptureProvider(api: api, storage: storage, trigger: ShotTrigger());

  test('미지원 기기면 unsupported', () async {
    api.availability = ArAvailability.unsupported;
    final p = make();
    await p.start('s1');
    expect(p.phase, ArCapturePhase.unsupported);
  });

  test('설치 필요면 needsInstall', () async {
    api.availability = ArAvailability.needsInstall;
    final p = make();
    await p.start('s1');
    expect(p.phase, ArCapturePhase.needsInstall);
  });

  test('트래킹 확보 → capturing, 첫 샷 저장 + 포즈 기록', () async {
    final p = make();
    await p.start('s1');
    expect(p.phase, ArCapturePhase.initializing);
    await api.emit(0, tracking: false);
    expect(p.phase, ArCapturePhase.initializing);
    await api.emit(0.1);
    expect(p.phase, ArCapturePhase.capturing);
    expect(p.photoCount, 1);
    expect(p.photos.first.filePath, endsWith('photo_001.jpg'));
    expect(p.photos.first.pose!.width, 1920);
    final saved = await storage.loadPhotos('s1');
    expect(saved.length, 1);
    expect(saved.first.pose, isNotNull);
  });

  test('25cm 걸으면 두 번째 샷, 조금 움직이면 안 찍힘', () async {
    final p = make();
    await p.start('s1');
    await api.emit(0);
    await api.emit(1, pos: [0.05, 0, 0]);
    expect(p.photoCount, 1);
    await api.emit(2, pos: [0.3, 0, 0]);
    expect(p.photoCount, 2);
    expect(p.trajectoryXZ.length, 2);
  });

  test('흐린 사진은 지우고 기록하지 않는다', () async {
    api.sharpness = 10;
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(p.photoCount, 0);
    expect(File(api.capturedPaths.first).existsSync(), isFalse);
    await api.emit(0.2, pos: [0.01, 0, 0]);
    expect(p.feedback, CaptureFeedback.blurry);
  });

  test('일시정지 중에는 안 찍는다', () async {
    final p = make();
    await p.start('s1');
    await api.emit(0);
    p.togglePause();
    await api.emit(1, pos: [0.5, 0, 0]);
    expect(p.photoCount, 1);
    expect(p.feedback, CaptureFeedback.paused);
    p.togglePause();
    await api.emit(2, pos: [0.6, 0, 0]);
    expect(p.photoCount, 2);
  });

  test('이어 찍기: 번호는 기존 최대+1, segment는 기존 최대+1', () async {
    const pose = CapturePose(
      position: [0, 0, 0],
      rotation: [0, 0, 0, 1],
      width: 1920,
      height: 1080,
      fx: 1,
      fy: 1,
      cx: 1,
      cy: 1,
      segment: 2,
      timestampNs: 1,
    );
    await storage.savePhotos('s1', [
      Photo(
          id: 'a',
          scanId: 's1',
          filePath: '${root.path}/s1/photo_001.jpg',
          capturedAt: DateTime(2026),
          pose: pose),
      Photo(
          id: 'b',
          scanId: 's1',
          filePath: '${root.path}/s1/photo_005.jpg',
          capturedAt: DateTime(2026),
          pose: pose),
    ]);
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(p.photoCount, 3);
    expect(p.photos.last.filePath, endsWith('photo_006.jpg'));
    expect(p.photos.last.pose!.segment, 3);
  });

  test('WRITE_FAILED면 error 단계', () async {
    api.errorCode = 'WRITE_FAILED';
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(p.phase, ArCapturePhase.error);
    expect(p.errorMessage, contains('저장 공간'));
  });

  test('세션 오류 이벤트면 error 단계', () async {
    final p = make();
    await p.start('s1');
    api.errors.add('camera busy');
    await pumpEventQueue();
    expect(p.phase, ArCapturePhase.error);
  });

  test('canFinish는 30장부터', () async {
    final p = make();
    await p.start('s1');
    for (var i = 0; i < 30; i++) {
      await api.emit(i.toDouble(), pos: [i * 0.3, 0, 0]);
    }
    expect(p.photoCount, 30);
    expect(p.canFinish, isTrue);
  });
}
```

- [ ] **Step 3: Run test to verify it fails**

Run: `flutter test test/features/ar_capture_provider_test.dart`
Expected: FAIL

- [ ] **Step 4: Write implementation**

```dart
// lib/features/capture/ar_capture_provider.dart
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../models/capture_pose.dart';
import '../../models/photo.dart';
import '../../services/ar_capture/ar_capture_channel.dart';
import '../../services/ar_capture/ar_pose_event.dart';
import '../../services/ar_capture/pose_math.dart';
import '../../services/ar_capture/shot_trigger.dart';
import '../../services/local_storage_service.dart';

enum ArCapturePhase {
  checking,
  needsInstall,
  unsupported,
  permissionDenied,
  initializing,
  capturing,
  error,
}

/// AR 사진 촬영 상태. 셔터 판정은 [ShotTrigger], 저장은 [LocalStorageService].
class ArCaptureProvider extends ChangeNotifier {
  ArCaptureProvider({
    ArCaptureApi? api,
    LocalStorageService? storage,
    ShotTrigger? trigger,
    this.minSharpness = 60,
  })  : _api = api ?? MethodChannelArCaptureApi(),
        _storage = storage ?? LocalStorageService(),
        _trigger = trigger ?? ShotTrigger();

  static const int minPhotos = 30;
  static const int recommendedPhotos = 80;
  static const int maxPhotos = 200;
  static const int _maxConsecutiveFailures = 5;
  static const int _loopHintNs = 5000000000;
  static final _photoIndex = RegExp(r'photo_(\d+)\.jpg$');

  final ArCaptureApi _api;
  final LocalStorageService _storage;
  final ShotTrigger _trigger;
  final double minSharpness;

  ArCapturePhase _phase = ArCapturePhase.checking;
  CaptureFeedback _feedback = CaptureFeedback.initializing;
  bool _paused = false;
  List<Photo> _photos = [];
  ArPoseEvent? _last;
  bool _busy = false;
  int _failures = 0;
  String? _errorMessage;
  int _segmentOffset = 0;
  int _nextIndex = 1;
  int _loopHintUntilNs = 0;
  int _shotFlashTick = 0;
  String _scanId = '';
  StreamSubscription<ArPoseEvent>? _poseSub;
  StreamSubscription<String>? _errSub;
  bool _disposed = false;

  ArCapturePhase get phase => _phase;
  CaptureFeedback get feedback => _feedback;
  bool get isPaused => _paused;
  List<Photo> get photos => List.unmodifiable(_photos);
  int get photoCount => _photos.length;
  bool get canFinish => _photos.length >= minPhotos;
  bool get hasReachedMax => _photos.length >= maxPhotos;
  String? get errorMessage => _errorMessage;

  /// 샷이 저장될 때마다 1씩 증가 — 화면 플래시 트리거.
  int get shotFlashTick => _shotFlashTick;

  bool get showLoopHint =>
      _last != null && _last!.timestampNs < _loopHintUntilNs;

  int get _currentSegment => _last?.segment ?? _segmentOffset;

  /// 현재 segment에서 찍은 샷 위치(XZ). 미니맵용.
  List<List<double>> get trajectoryXZ => [
        for (final p in _photos)
          if (p.pose != null && p.pose!.segment == _currentSegment)
            [p.pose!.position[0], p.pose!.position[2]],
      ];

  List<double>? get currentXZ =>
      _last == null ? null : [_last!.position[0], _last!.position[2]];

  List<double>? get headingXZ => _last == null ? null : forwardXZ(_last!.rotation);

  Future<void> start(String scanId) async {
    _scanId = scanId;
    await _poseSub?.cancel();
    await _errSub?.cancel();
    _photos = await _storage.loadPhotos(scanId);
    _computeResumeState();
    _phase = ArCapturePhase.checking;
    _notify();

    var a = await _api.checkAvailability();
    for (var i = 0; i < 20 && a == ArAvailability.checking; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      a = await _api.checkAvailability();
    }
    switch (a) {
      case ArAvailability.supported:
        _beginSession();
      case ArAvailability.needsInstall:
        _phase = ArCapturePhase.needsInstall;
      case ArAvailability.unsupported:
      case ArAvailability.checking:
        _phase = ArCapturePhase.unsupported;
    }
    _notify();
  }

  Future<void> requestInstall() async {
    final installed = await _api.requestInstall();
    if (installed) await start(_scanId);
  }

  void markPermissionDenied() {
    _phase = ArCapturePhase.permissionDenied;
    _notify();
  }

  void togglePause() {
    _paused = !_paused;
    _feedback = _paused ? CaptureFeedback.paused : CaptureFeedback.ok;
    _notify();
  }

  Future<void> manualCapture() async {
    if (_phase != ArCapturePhase.capturing || hasReachedMax) return;
    if (!_trigger.manualAllowed) return;
    await _shoot();
  }

  void _beginSession() {
    _phase = ArCapturePhase.initializing;
    _feedback = CaptureFeedback.initializing;
    _poseSub = _api.poseEvents.listen(_onPose);
    _errSub = _api.sessionErrors.listen((m) {
      _phase = ArCapturePhase.error;
      _errorMessage = '카메라를 시작하지 못했어요: $m';
      _notify();
    });
  }

  void _computeResumeState() {
    var maxSeg = -1;
    var maxIdx = 0;
    for (final p in _photos) {
      if (p.pose != null) maxSeg = math.max(maxSeg, p.pose!.segment);
      final m = _photoIndex.firstMatch(p.filePath);
      if (m != null) maxIdx = math.max(maxIdx, int.parse(m.group(1)!));
    }
    _segmentOffset = maxSeg + 1;
    _nextIndex = math.max(maxIdx, _photos.length) + 1;
  }

  void _onPose(ArPoseEvent raw) {
    final e = raw.withSegment(raw.segment + _segmentOffset);
    _last = e;
    if (_phase == ArCapturePhase.initializing) {
      if (!e.isTracking) {
        _notify();
        return;
      }
      _phase = ArCapturePhase.capturing;
      HapticFeedback.mediumImpact();
    }
    if (_phase != ArCapturePhase.capturing) return;

    final d = _trigger.evaluate(e);
    if (_trigger.consumeLoopCompleted()) {
      _loopHintUntilNs = e.timestampNs + _loopHintNs;
    }
    if (hasReachedMax) {
      _feedback = CaptureFeedback.maxReached;
    } else if (_paused) {
      _feedback = CaptureFeedback.paused;
    } else {
      _feedback = d.feedback;
      if (d.shoot && !_busy) unawaited(_shoot());
    }
    _notify();
  }

  Future<void> _shoot() async {
    if (_busy || _scanId.isEmpty) return;
    _busy = true;
    try {
      final dir = await _storage.getScanDirectory(_scanId);
      if (!await dir.exists()) await dir.create(recursive: true);
      final path =
          '${dir.path}/photo_${_nextIndex.toString().padLeft(3, '0')}.jpg';
      final r = await _api.capture(path);
      _failures = 0;
      _errorMessage = null;
      if (r.sharpness < minSharpness) {
        final f = File(r.path);
        if (await f.exists()) await f.delete();
        _trigger.recordRejected();
        return;
      }
      _photos.add(Photo(
        id: const Uuid().v4(),
        scanId: _scanId,
        filePath: r.path,
        capturedAt: DateTime.now(),
        sharpness: r.sharpness,
        pose: CapturePose(
          position: r.position,
          rotation: r.rotation,
          width: r.width,
          height: r.height,
          fx: r.fx,
          fy: r.fy,
          cx: r.cx,
          cy: r.cy,
          segment: r.segment + _segmentOffset,
          timestampNs: r.timestampNs,
        ),
      ));
      _nextIndex++;
      await _storage.savePhotos(_scanId, _photos);
      _trigger.recordShot(
        position: r.position,
        rotation: r.rotation,
        timestampNs: r.timestampNs,
      );
      _shotFlashTick++;
      HapticFeedback.lightImpact();
    } on ArCaptureException catch (e) {
      if (e.code == 'WRITE_FAILED') {
        _phase = ArCapturePhase.error;
        _errorMessage = '사진을 저장하지 못했어요. 저장 공간을 확인해 주세요.';
      } else {
        _failures++;
        if (_failures >= _maxConsecutiveFailures) {
          _errorMessage = '사진 저장에 계속 실패하고 있어요. 천천히 움직여 주세요.';
        }
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poseSub?.cancel();
    _errSub?.cancel();
    super.dispose();
  }
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `flutter test test/features/ar_capture_provider_test.dart`
Expected: PASS (10 tests)

- [ ] **Step 6: Commit**

```bash
git add lib/services/local_storage_service.dart lib/features/capture/ar_capture_provider.dart test/features/ar_capture_provider_test.dart
git commit -m "feat: AR 사진 촬영 상태 관리(ArCaptureProvider) — 자동 셔터, 흐림 탈락, 이어 찍기"
```

---

### Task 7: 촬영 화면 UI

**Files:**
- Modify: `pubspec.yaml` (`flutter pub add wakelock_plus`)
- Create: `lib/features/capture/widgets/ar_camera_preview.dart`
- Create: `lib/features/capture/widgets/capture_feedback_banner.dart`
- Create: `lib/features/capture/widgets/trajectory_minimap.dart`
- Create: `lib/features/capture/ar_capture_intro_sheet.dart`
- Create: `lib/features/capture/ar_capture_screen.dart`
- Test: `test/features/ar_capture_screen_test.dart`

**Interfaces:**
- Consumes: `ArCaptureProvider`, `ArCapturePhase` (Task 6), `CaptureFeedback` (Task 2), `HomeProvider.updateSessionPhotos/updateSessionStatus`, `ScanStatus.readyToUpload`, `LocalStorageService.isArIntroSeen/setArIntroSeen`, `showGeckoDialog`, `GeckoDialog`
- Produces:
  - `enum CameraPermissionResult { granted, denied, permanentlyDenied }`
  - `class ArCaptureScreen extends StatefulWidget { const ArCaptureScreen({required String scanId, WidgetBuilder? previewBuilder, Future<CameraPermissionResult> Function()? requestCameraPermission}) }`
  - `String feedbackMessage(CaptureFeedback f)`

- [ ] **Step 1: 의존성 추가**

Run: `flutter pub add wakelock_plus`
Expected: pubspec.yaml에 `wakelock_plus: ^1.x.x` 추가, 해석 성공

- [ ] **Step 2: Write the failing widget test**

```dart
// test/features/ar_capture_screen_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/capture/ar_capture_provider.dart';
import 'package:gecko/features/capture/ar_capture_screen.dart';
import 'package:gecko/features/home/home_provider.dart';
import 'package:gecko/models/photo.dart';
import 'package:gecko/services/ar_capture/ar_capture_channel.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/local_storage_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestStorage extends LocalStorageService {
  TestStorage(this.root);
  final Directory root;
  @override
  Future<Directory> getScanDirectory(String scanId) async =>
      Directory('${root.path}/$scanId');
}

class FakeArApi implements ArCaptureApi {
  final poses = StreamController<ArPoseEvent>.broadcast();
  @override
  Future<ArAvailability> checkAvailability() async => ArAvailability.supported;
  @override
  Future<bool> requestInstall() async => true;
  @override
  Stream<ArPoseEvent> get poseEvents => poses.stream;
  @override
  Stream<String> get sessionErrors => const Stream.empty();
  @override
  Future<ArCaptureResult> capture(String path) =>
      Completer<ArCaptureResult>().future; // 테스트에서는 촬영 완료 안 함
}

void main() {
  late Directory root;
  late FakeArApi api;
  late ArCaptureProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'ar_capture_intro_seen': true});
    root = Directory.systemTemp.createTempSync('arscreen');
    api = FakeArApi();
    provider = ArCaptureProvider(api: api, storage: TestStorage(root));
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => HomeProvider()),
        ChangeNotifierProvider.value(value: provider),
      ],
      child: MaterialApp(
        home: ArCaptureScreen(
          scanId: 's1',
          previewBuilder: (_) => const SizedBox.expand(),
          requestCameraPermission: () async => CameraPermissionResult.granted,
        ),
      ),
    ));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();
  }

  Future<void> emit(WidgetTester tester, {double? light = 0.5}) async {
    api.poses.add(ArPoseEvent(
      tracking: ArTracking.tracking,
      position: const [0, 0, 0],
      rotation: const [0, 0, 0, 1],
      lightIntensity: light,
      timestampNs: 1,
    ));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();
  }

  testWidgets('공간 인식 안내가 먼저 보인다', (tester) async {
    await pumpScreen(tester);
    // 배너와 가운데 안내 카드 두 곳에 뜬다
    expect(find.textContaining('공간을 인식'), findsWidgets);
  });

  testWidgets('어두우면 조명 안내 배너', (tester) async {
    await pumpScreen(tester);
    await emit(tester, light: 0.05);
    expect(find.textContaining('너무 어두워요'), findsOneWidget);
  });

  testWidgets('30장 미만이면 최소 장수 안내', (tester) async {
    await pumpScreen(tester);
    await emit(tester, light: 0.05);
    expect(find.textContaining('최소 30장'), findsOneWidget);
  });

  testWidgets('사진이 있으면 뒤로가기 시 확인 다이얼로그', (tester) async {
    await tester.runAsync(() async {
      Directory('${root.path}/s1').createSync(recursive: true);
      await TestStorage(root).savePhotos('s1', [
        Photo(
            id: 'a',
            scanId: 's1',
            filePath: '${root.path}/s1/photo_001.jpg',
            capturedAt: DateTime(2026)),
      ]);
    });
    await pumpScreen(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('1장은 저장됩니다'), findsOneWidget);
    await tester.tap(find.text('계속 찍기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1장은 저장됩니다'), findsNothing);
  });
}
```

- [ ] **Step 3: Run test to verify it fails**

Run: `flutter test test/features/ar_capture_screen_test.dart`
Expected: FAIL

- [ ] **Step 4: 위젯 구현**

```dart
// lib/features/capture/widgets/ar_camera_preview.dart
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';

/// ARCore 프리뷰 PlatformView (Hybrid Composition — GLSurfaceView는 이 방식 필요).
class ArCameraPreview extends StatelessWidget {
  const ArCameraPreview({super.key});

  static const viewType = 'gecko/ar_capture_view';

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return const Center(
        child: Text('이 플랫폼은 아직 지원하지 않아요',
            style: TextStyle(color: GeckoColors.glassText)),
      );
    }
    return PlatformViewLink(
      viewType: viewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) {
        return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: viewType,
          layoutDirection: TextDirection.ltr,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }
}
```

```dart
// lib/features/capture/widgets/capture_feedback_banner.dart
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../services/ar_capture/shot_trigger.dart';

String feedbackMessage(CaptureFeedback f) {
  switch (f) {
    case CaptureFeedback.initializing:
      return '폰을 좌우로 천천히 움직여 공간을 인식시켜 주세요';
    case CaptureFeedback.ok:
      return '좋아요, 천천히 계속 걸어 주세요';
    case CaptureFeedback.trackingLost:
      return '공간을 다시 찾는 중이에요. 천천히 움직여 주세요';
    case CaptureFeedback.trackingLostLong:
      return '마지막으로 찍은 곳 쪽으로 천천히 돌아가 보세요';
    case CaptureFeedback.tooDark:
      return '너무 어두워요. 조명을 켜 주세요';
    case CaptureFeedback.tooFast:
      return '조금 더 천천히 움직여 주세요';
    case CaptureFeedback.rotatingInPlace:
      return '제자리에서 돌지 말고 옆으로 걸어 주세요';
    case CaptureFeedback.blurry:
      return '사진이 흐려서 다시 찍을게요. 폰을 안정적으로 들어 주세요';
    case CaptureFeedback.paused:
      return '일시정지됨 · 자동 촬영이 멈춰 있어요';
    case CaptureFeedback.maxReached:
      return '최대 장수에 도달했어요. 완료를 눌러 주세요';
  }
}

Color _tone(CaptureFeedback f) {
  switch (f) {
    case CaptureFeedback.ok:
      return GeckoColors.success;
    case CaptureFeedback.initializing:
    case CaptureFeedback.paused:
    case CaptureFeedback.maxReached:
      return GeckoColors.info;
    case CaptureFeedback.trackingLostLong:
      return GeckoColors.error;
    case CaptureFeedback.trackingLost:
    case CaptureFeedback.tooDark:
    case CaptureFeedback.tooFast:
    case CaptureFeedback.rotatingInPlace:
    case CaptureFeedback.blurry:
      return GeckoColors.warning;
  }
}

/// 촬영 피드백 한 줄. 한 번에 하나만 보여준다.
class CaptureFeedbackBanner extends StatelessWidget {
  const CaptureFeedbackBanner({super.key, required this.feedback, this.error});

  final CaptureFeedback feedback;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final text = error ?? feedbackMessage(feedback);
    final tone = error != null ? GeckoColors.error : _tone(feedback);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Container(
        key: ValueKey(text),
        padding: const EdgeInsets.symmetric(
            horizontal: GeckoDimensions.md, vertical: 10),
        decoration: BoxDecoration(
          color: GeckoColors.darkBackground.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
          border: Border.all(color: tone.withValues(alpha: 0.9), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
            ),
            const SizedBox(width: GeckoDimensions.sm),
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: GeckoColors.glassText,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

```dart
// lib/features/capture/widgets/trajectory_minimap.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';

/// 위에서 내려다본 촬영 궤적(XZ 평면). 점=샷, 삼각형=현재 위치·방향, 링=시작점.
class TrajectoryMinimap extends StatelessWidget {
  const TrajectoryMinimap({
    super.key,
    required this.shots,
    this.current,
    this.heading,
    this.size = 112,
  });

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: GeckoColors.darkBackground.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
        border: Border.all(color: GeckoColors.glassBorderStrong),
      ),
      child: CustomPaint(
        painter: _MinimapPainter(shots, current, heading),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter(this.shots, this.current, this.heading);

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;

  static const double _minExtentM = 2.0;
  static const double _pad = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [...shots, if (current != null) current!];
    if (pts.isEmpty) return;
    var minX = pts.first[0], maxX = pts.first[0];
    var minZ = pts.first[1], maxZ = pts.first[1];
    for (final p in pts) {
      minX = math.min(minX, p[0]);
      maxX = math.max(maxX, p[0]);
      minZ = math.min(minZ, p[1]);
      maxZ = math.max(maxZ, p[1]);
    }
    final extent = math.max(_minExtentM, math.max(maxX - minX, maxZ - minZ));
    final cx = (minX + maxX) / 2;
    final cz = (minZ + maxZ) / 2;
    final scale = (size.width - _pad * 2) / extent;
    Offset map(List<double> p) => Offset(
          size.width / 2 + (p[0] - cx) * scale,
          size.height / 2 + (p[1] - cz) * scale,
        );

    if (shots.isNotEmpty) {
      canvas.drawCircle(
        map(shots.first),
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = GeckoColors.success,
      );
    }
    final dot = Paint()..color = GeckoColors.glassText.withValues(alpha: 0.85);
    for (final s in shots) {
      canvas.drawCircle(map(s), 2.2, dot);
    }

    final c = current;
    final h = heading;
    if (c != null) {
      final o = map(c);
      final dir = (h == null) ? const Offset(0, -1) : Offset(h[0], h[1]);
      final side = Offset(-dir.dy, dir.dx);
      final path = Path()
        ..moveTo(o.dx + dir.dx * 8, o.dy + dir.dy * 8)
        ..lineTo(o.dx - dir.dx * 5 + side.dx * 5, o.dy - dir.dy * 5 + side.dy * 5)
        ..lineTo(o.dx - dir.dx * 5 - side.dx * 5, o.dy - dir.dy * 5 - side.dy * 5)
        ..close();
      canvas.drawPath(path, Paint()..color = GeckoColors.secondary);
    }
  }

  @override
  bool shouldRepaint(_MinimapPainter old) =>
      old.shots.length != shots.length ||
      old.current != current ||
      old.heading != heading;
}
```

```dart
// lib/features/capture/ar_capture_intro_sheet.dart
import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_button.dart';

/// 첫 촬영 전 한 장짜리 체크리스트. '다시 보지 않기'를 골랐으면 true.
Future<bool> showArCaptureIntro(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => const _IntroSheet(),
  );
  return result ?? false;
}

class _IntroSheet extends StatefulWidget {
  const _IntroSheet();
  @override
  State<_IntroSheet> createState() => _IntroSheetState();
}

class _IntroSheetState extends State<_IntroSheet> {
  bool _dontShow = false;

  static const _items = [
    (Icons.lightbulb_outline, '조명을 모두 켜 주세요'),
    (Icons.door_front_door_outlined, '문과 커튼을 열어 두세요'),
    (Icons.directions_walk, '벽에서 1.5~2m 떨어져 천천히 걸어 주세요'),
    (Icons.sync_disabled, '제자리에서 돌기만 하면 3D가 만들어지지 않아요'),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(GeckoDimensions.lg,
            GeckoDimensions.lg, GeckoDimensions.lg, GeckoDimensions.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('촬영 전에 확인해 주세요',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: GeckoDimensions.xs),
            Text('걸어 다니기만 하면 앱이 알아서 사진을 찍어요.',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: GeckoColors.textSecondary)),
            const SizedBox(height: GeckoDimensions.md),
            for (final (icon, text) in _items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Icon(icon, color: GeckoColors.secondary, size: 22),
                  const SizedBox(width: GeckoDimensions.sm),
                  Expanded(child: Text(text)),
                ]),
              ),
            const SizedBox(height: GeckoDimensions.sm),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _dontShow,
              onChanged: (v) => setState(() => _dontShow = v ?? false),
              title: const Text('다시 보지 않기'),
            ),
            GeckoPrimaryButton(
              text: '시작하기',
              onPressed: () => Navigator.of(context).pop(_dontShow),
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 5: 화면 구현**

```dart
// lib/features/capture/ar_capture_screen.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../models/scan_status.dart';
import '../../services/local_storage_service.dart';
import '../home/home_provider.dart';
import 'ar_capture_intro_sheet.dart';
import 'ar_capture_provider.dart';
import 'widgets/ar_camera_preview.dart';
import 'widgets/capture_feedback_banner.dart';
import 'widgets/trajectory_minimap.dart';

enum CameraPermissionResult { granted, denied, permanentlyDenied }

Future<CameraPermissionResult> _defaultPermission() async {
  final s = await Permission.camera.request();
  if (s.isGranted) return CameraPermissionResult.granted;
  if (s.isPermanentlyDenied) return CameraPermissionResult.permanentlyDenied;
  return CameraPermissionResult.denied;
}

/// ARCore 기반 사진 자동 촬영 화면. 세로 고정, 화면 꺼짐 방지.
class ArCaptureScreen extends StatefulWidget {
  const ArCaptureScreen({
    super.key,
    required this.scanId,
    this.previewBuilder,
    this.requestCameraPermission,
  });

  final String scanId;

  /// 테스트용 프리뷰 교체. null이면 ARCore PlatformView.
  final WidgetBuilder? previewBuilder;
  final Future<CameraPermissionResult> Function()? requestCameraPermission;

  @override
  State<ArCaptureScreen> createState() => _ArCaptureScreenState();
}

class _ArCaptureScreenState extends State<ArCaptureScreen>
    with WidgetsBindingObserver {
  final _storage = LocalStorageService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _setWakelock(true);
    Future.microtask(_init);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []);
    _setWakelock(false);
    super.dispose();
  }

  Future<void> _setWakelock(bool on) async {
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {
      // 테스트·미지원 환경에서는 무시
    }
  }

  Future<void> _init() async {
    final provider = context.read<ArCaptureProvider>();
    final perm = await (widget.requestCameraPermission ?? _defaultPermission)();
    if (!mounted) return;
    if (perm != CameraPermissionResult.granted) {
      provider.markPermissionDenied();
      return;
    }
    await provider.start(widget.scanId);
    if (!mounted || provider.phase != ArCapturePhase.initializing) return;
    if (!await _storage.isArIntroSeen() && mounted) {
      final dontShow = await showArCaptureIntro(context);
      if (dontShow) await _storage.setArIntroSeen();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final provider = context.read<ArCaptureProvider>();
    // Play 스토어에서 ARCore 설치 후 돌아온 경우 재확인
    if (provider.phase == ArCapturePhase.needsInstall) {
      provider.start(widget.scanId);
    }
  }

  Future<void> _saveProgress() async {
    final provider = context.read<ArCaptureProvider>();
    final home = context.read<HomeProvider>();
    if (provider.photoCount == 0) return;
    await home.updateSessionPhotos(
        widget.scanId, provider.photoCount, provider.photos.first.filePath);
  }

  Future<void> _confirmExit() async {
    final provider = context.read<ArCaptureProvider>();
    final navigator = Navigator.of(context);
    if (provider.photoCount == 0) {
      navigator.pop();
      return;
    }
    final leave = await showGeckoDialog<bool>(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: '촬영을 멈출까요?',
        icon: Icons.pause_circle_outline,
        message:
            '지금까지 찍은 ${provider.photoCount}장은 저장됩니다. 나중에 이어서 찍을 수 있어요.',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('계속 찍기'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('나가기'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    await _saveProgress();
    if (mounted) navigator.pop();
  }

  Future<void> _finish() async {
    final home = context.read<HomeProvider>();
    await _saveProgress();
    await home.updateSessionStatus(widget.scanId, ScanStatus.readyToUpload);
    if (mounted) context.pushReplacement('/upload/${widget.scanId}');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ArCaptureProvider>();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        backgroundColor: GeckoColors.darkBackground,
        body: _body(p),
      ),
    );
  }

  Widget _body(ArCaptureProvider p) {
    switch (p.phase) {
      case ArCapturePhase.checking:
        return const Center(
            child: CircularProgressIndicator(color: GeckoColors.glassText));
      case ArCapturePhase.needsInstall:
        return _InfoState(
          icon: Icons.download_outlined,
          title: 'AR 구성요소 설치가 필요해요',
          message: '3D 사진 촬영에는 Google Play AR 서비스가 필요합니다.',
          primaryLabel: '설치하기',
          onPrimary: p.requestInstall,
          onBack: () => Navigator.of(context).pop(),
        );
      case ArCapturePhase.unsupported:
        return _InfoState(
          icon: Icons.phonelink_erase_outlined,
          title: '이 기기는 3D 사진 촬영을 지원하지 않아요',
          message: "공정 화면의 3D 스캔에서 '영상 촬영'을 선택해 주세요.",
          primaryLabel: '돌아가기',
          onPrimary: () => Navigator.of(context).pop(),
        );
      case ArCapturePhase.permissionDenied:
        return _InfoState(
          icon: Icons.no_photography_outlined,
          title: '카메라 권한이 필요해요',
          message: '3D 촬영을 위해 카메라 접근을 허용해 주세요.',
          primaryLabel: '설정 열기',
          onPrimary: openAppSettings,
          onBack: () => Navigator.of(context).pop(),
        );
      case ArCapturePhase.error:
        return _InfoState(
          icon: Icons.error_outline,
          title: '촬영을 계속할 수 없어요',
          message: p.errorMessage ?? '알 수 없는 오류가 발생했어요.',
          primaryLabel: '다시 시도',
          onPrimary: () => p.start(widget.scanId),
          onBack: _confirmExit,
        );
      case ArCapturePhase.initializing:
      case ArCapturePhase.capturing:
        return _captureView(p);
    }
  }

  Widget _captureView(ArCaptureProvider p) {
    final initializing = p.phase == ArCapturePhase.initializing;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.previewBuilder?.call(context) ?? const ArCameraPreview(),
        _ShotFlash(tick: p.shotFlashTick),
        SafeArea(
          child: Column(
            children: [
              _TopBar(count: p.photoCount, onClose: _confirmExit),
              const SizedBox(height: GeckoDimensions.sm),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: GeckoDimensions.md),
                child: CaptureFeedbackBanner(
                  feedback: p.feedback,
                  error: p.errorMessage,
                ),
              ),
              if (p.showLoopHint)
                Padding(
                  padding: const EdgeInsets.only(top: GeckoDimensions.sm),
                  child: _Chip(
                    icon: Icons.check_circle_outline,
                    text: '한 바퀴 완료! 폰 높이를 바꿔 한 바퀴 더 돌면 더 좋아요',
                  ),
                ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(
                    right: GeckoDimensions.md, bottom: GeckoDimensions.sm),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TrajectoryMinimap(
                    shots: p.trajectoryXZ,
                    current: p.currentXZ,
                    heading: p.headingXZ,
                  ),
                ),
              ),
              _BottomControls(
                paused: p.isPaused,
                canShoot: !initializing && !p.hasReachedMax,
                canFinish: p.canFinish,
                count: p.photoCount,
                onPause: initializing ? null : p.togglePause,
                onShutter: p.manualCapture,
                onFinish: _finish,
              ),
            ],
          ),
        ),
        if (initializing) const _InitializingOverlay(),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.count, required this.onClose});
  final int count;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final progress =
        math.min(1.0, count / ArCaptureProvider.recommendedPhotos);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          GeckoDimensions.xs, GeckoDimensions.xs, GeckoDimensions.md, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.close, color: GeckoColors.glassText),
            onPressed: onClose,
          ),
          const SizedBox(width: GeckoDimensions.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$count장 / 권장 ${ArCaptureProvider.recommendedPhotos}',
                  style: const TextStyle(
                    color: GeckoColors.glassText,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusFull),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: GeckoColors.glassFillStrong,
                    color: progress >= 1
                        ? GeckoColors.success
                        : GeckoColors.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomControls extends StatelessWidget {
  const _BottomControls({
    required this.paused,
    required this.canShoot,
    required this.canFinish,
    required this.count,
    required this.onPause,
    required this.onShutter,
    required this.onFinish,
  });

  final bool paused;
  final bool canShoot;
  final bool canFinish;
  final int count;
  final VoidCallback? onPause;
  final VoidCallback onShutter;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(GeckoDimensions.lg,
          GeckoDimensions.md, GeckoDimensions.lg, GeckoDimensions.lg),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            GeckoColors.darkBackground.withValues(alpha: 0.75),
            GeckoColors.darkBackground.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!canFinish)
            Padding(
              padding: const EdgeInsets.only(bottom: GeckoDimensions.sm),
              child: Text(
                '최소 ${ArCaptureProvider.minPhotos}장이 필요해요 ($count/${ArCaptureProvider.minPhotos})',
                style: const TextStyle(
                    color: GeckoColors.glassTextMuted, fontSize: 12),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _RoundAction(
                icon: paused ? Icons.play_arrow : Icons.pause,
                label: paused ? '재개' : '일시정지',
                onTap: onPause,
              ),
              GestureDetector(
                onTap: canShoot ? onShutter : null,
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: GeckoColors.glassText
                          .withValues(alpha: canShoot ? 1 : 0.4),
                      width: 4,
                    ),
                  ),
                  child: Container(
                    margin: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: GeckoColors.glassText
                          .withValues(alpha: canShoot ? 0.9 : 0.3),
                    ),
                  ),
                ),
              ),
              _RoundAction(
                icon: Icons.check,
                label: '완료',
                highlighted: canFinish,
                onTap: canFinish ? onFinish : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fill = highlighted
        ? GeckoColors.secondary
        : GeckoColors.glassFillStrong;
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: GeckoColors.glassBorderStrong),
              ),
              child: Icon(icon, color: GeckoColors.glassText),
            ),
            const SizedBox(height: 4),
            Text(label,
                style: const TextStyle(
                    color: GeckoColors.glassText, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: GeckoDimensions.md),
      padding: const EdgeInsets.symmetric(
          horizontal: GeckoDimensions.md, vertical: 8),
      decoration: BoxDecoration(
        color: GeckoColors.success.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: GeckoColors.glassText, size: 18),
        const SizedBox(width: 6),
        Flexible(
          child: Text(text,
              style: const TextStyle(
                  color: GeckoColors.glassText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

class _InitializingOverlay extends StatelessWidget {
  const _InitializingOverlay();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: Container(
          margin: const EdgeInsets.all(GeckoDimensions.xl),
          padding: const EdgeInsets.all(GeckoDimensions.lg),
          decoration: BoxDecoration(
            color: GeckoColors.darkBackground.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusXl),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.swap_horiz, color: GeckoColors.glassText, size: 44),
              SizedBox(height: GeckoDimensions.sm),
              Text(
                '폰을 좌우로 천천히 움직여\n공간을 인식시켜 주세요',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: GeckoColors.glassText,
                    fontSize: 15,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 샷이 저장될 때 가장자리가 잠깐 밝아진다.
class _ShotFlash extends StatelessWidget {
  const _ShotFlash({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(tick),
        tween: Tween(begin: tick == 0 ? 0 : 0.7, end: 0),
        duration: const Duration(milliseconds: 280),
        builder: (_, v, __) => Container(
          decoration: BoxDecoration(
            border: Border.all(
                color: GeckoColors.glassText.withValues(alpha: v), width: 6),
          ),
        ),
      ),
    );
  }
}

class _InfoState extends StatelessWidget {
  const _InfoState({
    required this.icon,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    this.onBack,
  });

  final IconData icon;
  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 56, color: GeckoColors.glassText),
            const SizedBox(height: GeckoDimensions.md),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: GeckoColors.glassText,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: GeckoDimensions.sm),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: GeckoColors.glassTextMuted, fontSize: 14)),
            const SizedBox(height: GeckoDimensions.lg),
            FilledButton(onPressed: onPrimary, child: Text(primaryLabel)),
            if (onBack != null)
              TextButton(
                onPressed: onBack,
                child: const Text('돌아가기',
                    style: TextStyle(color: GeckoColors.glassTextMuted)),
              ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 6: Run test to verify it passes**

Run: `flutter test test/features/ar_capture_screen_test.dart`
Expected: PASS (4 tests)

- [ ] **Step 7: Commit**

```bash
git add pubspec.yaml pubspec.lock lib/features/capture/ar_capture_screen.dart lib/features/capture/ar_capture_intro_sheet.dart lib/features/capture/widgets/ar_camera_preview.dart lib/features/capture/widgets/capture_feedback_banner.dart lib/features/capture/widgets/trajectory_minimap.dart test/features/ar_capture_screen_test.dart
git commit -m "feat: AR 사진 촬영 화면 — 피드백 배너, 궤적 미니맵, 사전 안내, 나가기 보호"
```

---

### Task 8: 새 서버 업로드 계약 + 배치 업로더

**Files:**
- Modify: `lib/core/constants/api_constants.dart`
- Modify: `lib/core/constants/feature_flags.dart`
- Create: `lib/services/batch_uploader.dart`
- Modify: `lib/services/api_service.dart`
- Test: `test/services/batch_uploader_test.dart`

**Interfaces:**
- Consumes: `fileNameOf` (Task 3)
- Produces:
  - `ApiConstants.defaultIterations = 15000`, `scans`, `scanEndpoint(id)`, `scanPhotosEndpoint(id)`, `scanPosesEndpoint(id)`, `scanProcessEndpoint(id)`, `scanStatusEndpoint(id)`
  - `FeatureFlags.scanApiV2 = false`
  - `abstract class ScanUploadApi { Future<String> createScan(); Future<void> uploadPhotoBatch(String scanId, List<String> photoPaths); Future<Set<String>> getReceivedFiles(String scanId); Future<void> uploadPoses(String scanId, String posesPath); Future<void> startProcessing(String scanId, {required int iterations}); }`
  - `class BatchUploader { BatchUploader({required ScanUploadApi api, int batchSize = 20, int maxRetries = 3, Future<void> Function(Duration)? delay}); Future<String> upload({String? existingScanId, required List<String> photoPaths, String? posesPath, required int iterations, void Function(String scanId)? onScanCreated, void Function(int uploaded, int total)? onProgress}); }` — 반환값은 상태 폴링에 쓸 scan_id.
  - `ApiService implements ScanUploadApi`; `createJobFromPhotos({..., String? posesPath})`; `getProcessingStatus`는 플래그에 따라 엔드포인트 선택.

- [ ] **Step 1: Write the failing test**

```dart
// test/services/batch_uploader_test.dart
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/batch_uploader.dart';

DioException http(int status) => DioException(
      requestOptions: RequestOptions(path: '/x'),
      response: Response(requestOptions: RequestOptions(path: '/x'), statusCode: status),
      type: DioExceptionType.badResponse,
    );

DioException network() => DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.connectionError,
    );

class FakeUploadApi implements ScanUploadApi {
  int createCalls = 0;
  final batches = <List<String>>[];
  Set<String> received = {};
  String? poses;
  int? processedIterations;
  int maxBatch = 1 << 30; // 이보다 크면 413
  final failures = <DioException>[]; // uploadPhotoBatch에서 순서대로 던짐
  int badRequestOn = -1;

  @override
  Future<String> createScan() async {
    createCalls++;
    return 'scan_new';
  }

  @override
  Future<void> uploadPhotoBatch(String scanId, List<String> photoPaths) async {
    if (photoPaths.length > maxBatch) throw http(413);
    if (failures.isNotEmpty) throw failures.removeAt(0);
    if (batches.length == badRequestOn) throw http(400);
    batches.add(photoPaths);
  }

  @override
  Future<Set<String>> getReceivedFiles(String scanId) async => received;

  @override
  Future<void> uploadPoses(String scanId, String posesPath) async =>
      poses = posesPath;

  @override
  Future<void> startProcessing(String scanId, {required int iterations}) async =>
      processedIterations = iterations;
}

List<String> paths(int n) => [
      for (var i = 1; i <= n; i++)
        '/d/photo_${i.toString().padLeft(3, '0')}.jpg'
    ];

void main() {
  late FakeUploadApi api;
  late List<Duration> delays;
  late BatchUploader uploader;

  setUp(() {
    api = FakeUploadApi();
    delays = [];
    uploader = BatchUploader(api: api, delay: (d) async => delays.add(d));
  });

  test('새 업로드: 20장씩, 진행률, poses, 처리 시작', () async {
    final progress = <String>[];
    String? created;
    final id = await uploader.upload(
      photoPaths: paths(45),
      posesPath: '/d/poses.json',
      iterations: 15000,
      onScanCreated: (s) => created = s,
      onProgress: (d, t) => progress.add('$d/$t'),
    );
    expect(id, 'scan_new');
    expect(created, 'scan_new');
    expect(api.batches.map((b) => b.length), [20, 20, 5]);
    expect(progress, ['0/45', '20/45', '40/45', '45/45']);
    expect(api.poses, '/d/poses.json');
    expect(api.processedIterations, 15000);
  });

  test('이어 올리기: 서버가 받은 파일은 건너뛴다', () async {
    api.received = {for (final p in paths(25)) p.split('/').last};
    final progress = <String>[];
    final id = await uploader.upload(
      existingScanId: 'scan_old',
      photoPaths: paths(45),
      iterations: 15000,
      onProgress: (d, t) => progress.add('$d/$t'),
    );
    expect(id, 'scan_old');
    expect(api.createCalls, 0);
    expect(api.batches.expand((b) => b).length, 20);
    expect(api.batches.first.first, '/d/photo_026.jpg');
    expect(progress.first, '25/45');
    expect(progress.last, '45/45');
  });

  test('네트워크·5xx는 1s, 2s 백오프로 재시도', () async {
    api.failures.addAll([network(), http(503)]);
    await uploader.upload(photoPaths: paths(3), iterations: 1);
    expect(api.batches.length, 1);
    expect(delays, [const Duration(seconds: 1), const Duration(seconds: 2)]);
  });

  test('재시도 3번 넘게 실패하면 에러', () async {
    api.failures.addAll([network(), network(), network(), network()]);
    await expectLater(
        uploader.upload(photoPaths: paths(3), iterations: 1),
        throwsA(isA<DioException>()));
    expect(delays.length, 3);
  });

  test('413이면 배치를 절반으로 줄인다', () async {
    api.maxBatch = 8;
    await uploader.upload(photoPaths: paths(20), iterations: 1);
    expect(api.batches.map((b) => b.length), [5, 5, 5, 5]);
  });

  test('1장에서도 413이면 에러', () async {
    api.maxBatch = 0;
    await expectLater(
        uploader.upload(photoPaths: paths(2), iterations: 1),
        throwsA(isA<DioException>()));
  });

  test('400은 재시도 없이 바로 에러', () async {
    api.badRequestOn = 0;
    await expectLater(
        uploader.upload(photoPaths: paths(2), iterations: 1),
        throwsA(isA<DioException>()));
    expect(delays, isEmpty);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/services/batch_uploader_test.dart`
Expected: FAIL

- [ ] **Step 3: 상수·플래그**

`lib/core/constants/api_constants.dart`에서 `static String jobLogEndpoint(...)` 줄 다음에 추가:

```dart

  // 학습 iterations 기본값 (서버팀 요청 15000)
  static const int defaultIterations = 15000;

  // ── 새 서버 계약 (FeatureFlags.scanApiV2) ──
  static const String scans = '/scans';
  static String scanEndpoint(String id) => '/scans/$id';
  static String scanPhotosEndpoint(String id) => '/scans/$id/photos';
  static String scanPosesEndpoint(String id) => '/scans/$id/poses';
  static String scanProcessEndpoint(String id) => '/scans/$id/process';
  static String scanStatusEndpoint(String id) => '/scans/$id/status';
```

`lib/core/constants/feature_flags.dart`의 `unityViewerEnabled` 선언 다음에 추가:

```dart

  /// 새 서버 업로드 계약(/scans, 배치 업로드·이어 올리기) 사용 여부.
  /// 서버 주소가 그대로(api.9ecko.com)라 URL로 구분할 수 없어 플래그로 전환한다.
  /// 서버팀이 새 API를 올리는 날 true로 바꿔 배포하고, 이후 옛 /jobs 경로를 지운다.
  /// 계약: docs/superpowers/specs/2026-09-27-ar-photo-capture-design.md §4.3
  static const bool scanApiV2 = false;
```

- [ ] **Step 4: BatchUploader 구현**

```dart
// lib/services/batch_uploader.dart
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../core/utils/file_name.dart';

/// 새 서버 업로드 계약 (spec §4.3). ApiService가 구현한다.
abstract class ScanUploadApi {
  Future<String> createScan();
  Future<void> uploadPhotoBatch(String scanId, List<String> photoPaths);
  Future<Set<String>> getReceivedFiles(String scanId);
  Future<void> uploadPoses(String scanId, String posesPath);
  Future<void> startProcessing(String scanId, {required int iterations});
}

/// 사진을 배치로 나눠 올리고, 끊기면 이어 올린다.
/// - 네트워크 오류·5xx: 1s, 2s, 4s 백오프로 최대 [maxRetries]회 재시도
/// - 413: 배치 크기를 절반으로 줄여 계속 (1장에서도 413이면 에러)
/// - 그 밖의 4xx: 즉시 에러
class BatchUploader {
  BatchUploader({
    required this.api,
    this.batchSize = 20,
    this.maxRetries = 3,
    Future<void> Function(Duration)? delay,
  }) : _delay = delay ?? Future<void>.delayed;

  final ScanUploadApi api;
  final int batchSize;
  final int maxRetries;
  final Future<void> Function(Duration) _delay;

  Future<String> upload({
    String? existingScanId,
    required List<String> photoPaths,
    String? posesPath,
    required int iterations,
    void Function(String scanId)? onScanCreated,
    void Function(int uploaded, int total)? onProgress,
  }) async {
    final scanId = existingScanId ?? await _retry(api.createScan);
    if (existingScanId == null) onScanCreated?.call(scanId);

    final received = existingScanId == null
        ? <String>{}
        : await _retry(() => api.getReceivedFiles(scanId));
    final total = photoPaths.length;
    final pending = [
      for (final p in photoPaths)
        if (!received.contains(fileNameOf(p))) p,
    ];
    var done = total - pending.length;
    onProgress?.call(done, total);

    var size = batchSize;
    var i = 0;
    while (i < pending.length) {
      final end = math.min(i + size, pending.length);
      final batch = pending.sublist(i, end);
      try {
        await _retry(() => api.uploadPhotoBatch(scanId, batch));
      } on DioException catch (e) {
        if (e.response?.statusCode == 413 && size > 1) {
          size = math.max(1, size ~/ 2);
          continue;
        }
        rethrow;
      }
      i = end;
      done += batch.length;
      onProgress?.call(done, total);
    }

    if (posesPath != null) {
      await _retry(() => api.uploadPoses(scanId, posesPath));
    }
    await _retry(() => api.startProcessing(scanId, iterations: iterations));
    return scanId;
  }

  Future<T> _retry<T>(Future<T> Function() fn) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await fn();
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        final retriable = status == null || status >= 500;
        if (!retriable || attempt >= maxRetries) rethrow;
        await _delay(Duration(seconds: 1 << attempt));
      }
    }
  }
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `flutter test test/services/batch_uploader_test.dart`
Expected: PASS (7 tests)

- [ ] **Step 6: ApiService 확장**

`lib/services/api_service.dart` 상단 import에 추가:

```dart
import '../core/constants/feature_flags.dart';
import '../core/utils/file_name.dart';
import 'batch_uploader.dart';
```

클래스 선언을 `class ApiService implements ScanUploadApi {`로 바꾼다.

`createJobFromPhotos`를 교체(포즈 필드 추가, 기본 iterations 상수 사용):

```dart
  /// 사진 N장 업로드하고 처리 작업 생성 (gs_docker POST /jobs).
  /// 'files' 필드(복수)로 multipart에 N개 첨부. [posesPath]가 있으면 'poses' 필드로 첨부.
  Future<String> createJobFromPhotos({
    required List<String> photoPaths,
    String? posesPath,
    String trainer = 'gsplat',
    int iterations = ApiConstants.defaultIterations,
    void Function(double)? onProgress,
  }) async {
    if (photoPaths.isEmpty) {
      throw Exception('업로드할 사진이 없습니다');
    }

    final formData = FormData();
    for (final p in photoPaths) {
      formData.files.add(MapEntry(
          'files', await MultipartFile.fromFile(p, filename: fileNameOf(p))));
    }
    if (posesPath != null) {
      formData.files.add(MapEntry('poses',
          await MultipartFile.fromFile(posesPath, filename: 'poses.json')));
    }
    formData.fields.addAll([
      MapEntry('trainer', trainer),
      MapEntry('iterations', iterations.toString()),
    ]);

    return _postJob(formData, onProgress);
  }
```

`createJobFromVideo`의 `int iterations = 15000,`을 `int iterations = ApiConstants.defaultIterations,`로 바꾼다.

`getProcessingStatus`의 엔드포인트 줄을 교체:

```dart
    final response = await _dio.get(
      FeatureFlags.scanApiV2
          ? ApiConstants.scanStatusEndpoint(serverId)
          : ApiConstants.jobStatusEndpoint(serverId),
    );
```

클래스 끝(`downloadModel` 다음)에 추가:

```dart
  // ── 새 서버 계약 (FeatureFlags.scanApiV2) ─────────────────────

  Options get _longOptions => Options(
        sendTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
        receiveTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
      );

  @override
  Future<String> createScan() async {
    final res = await _dio.post(ApiConstants.scans);
    final data = res.data;
    final id = data is Map ? (data['scan_id'] ?? data['id']) : null;
    if (id == null) throw Exception('서버 응답에 scan_id가 없습니다: $data');
    return id.toString();
  }

  @override
  Future<void> uploadPhotoBatch(String scanId, List<String> photoPaths) async {
    final form = FormData();
    for (final p in photoPaths) {
      form.files.add(MapEntry(
          'files', await MultipartFile.fromFile(p, filename: fileNameOf(p))));
    }
    await _dio.post(ApiConstants.scanPhotosEndpoint(scanId),
        data: form, options: _longOptions);
  }

  @override
  Future<Set<String>> getReceivedFiles(String scanId) async {
    final res = await _dio.get(ApiConstants.scanEndpoint(scanId));
    final data = res.data;
    final list = data is Map ? data['received'] : null;
    return list is List ? list.map((e) => e.toString()).toSet() : <String>{};
  }

  @override
  Future<void> uploadPoses(String scanId, String posesPath) async {
    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(posesPath, filename: 'poses.json'),
    });
    await _dio.post(ApiConstants.scanPosesEndpoint(scanId),
        data: form, options: _longOptions);
  }

  @override
  Future<void> startProcessing(String scanId, {required int iterations}) async {
    await _dio.post(ApiConstants.scanProcessEndpoint(scanId),
        data: {'iterations': iterations});
  }
```

- [ ] **Step 7: Analyze + 전체 테스트**

Run: `flutter analyze lib/services lib/core && flutter test test/services/`
Expected: No issues, 전부 PASS

- [ ] **Step 8: Commit**

```bash
git add lib/core/constants/api_constants.dart lib/core/constants/feature_flags.dart lib/services/batch_uploader.dart lib/services/api_service.dart test/services/batch_uploader_test.dart
git commit -m "feat: 새 서버 업로드 계약(배치·이어 올리기·재시도) + poses 필드 (scanApiV2 플래그)"
```

---

### Task 9: 업로드 흐름 연결 + 진입점 + 영상 전용 정리

**Files:**
- Modify: `lib/models/scan_session.dart` (`uploadScanId`)
- Modify: `lib/features/home/home_provider.dart` (`updateSessionUploadScanId`)
- Modify: `lib/repositories/scan_repository.dart`
- Modify: `lib/features/upload/upload_provider.dart`
- Modify: `lib/features/upload/upload_screen.dart`
- Modify: `lib/app.dart` (`/capture/:scanId` 분기)
- Modify: `lib/features/projects/project_stages_screen.dart` (사진 촬영 항목)
- Modify: `lib/features/capture/capture_provider.dart`, `lib/features/capture/capture_screen.dart` (영상 전용)
- Delete: `lib/features/capture/widgets/capture_button.dart`, `photo_counter.dart`, `shutter_mode_toggle.dart`, `lib/models/photo_shutter_mode.dart`
- Test: `test/models/scan_session_test.dart`

**Interfaces:**
- Consumes: `BatchUploader`, `ScanUploadApi` (Task 8), `PosesExporter` (Task 3), `ArCaptureProvider`, `ArCaptureScreen` (Task 6, 7), `FeatureFlags.scanApiV2`, `ApiConstants.defaultIterations`
- Produces: `ScanSession.uploadScanId`; `HomeProvider.updateSessionUploadScanId(String scanId, String uploadScanId)`; `ScanRepository({required ApiService api, LocalStorageService? storage, bool? useScanApiV2})`; `createAndUploadScan({..., void Function(int uploaded, int total)? onPhotoProgress, void Function(String scanId)? onScanCreated})`; `UploadProvider.uploadedPhotos`, `totalPhotos`, `uploadToServer(String scanId, ScanSession session, {void Function(String)? onUploadScanCreated})`

- [ ] **Step 1: Write the failing test**

```dart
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/scan_session_test.dart`
Expected: FAIL (`uploadScanId` 없음)

- [ ] **Step 3: ScanSession + HomeProvider**

`lib/models/scan_session.dart`:
- 필드 `String? recordPhase;` 다음에 추가:

```dart

  /// 새 서버 계약에서 받은 scan_id. 업로드가 끊겼을 때 이어 올리기에 쓴다.
  String? uploadScanId;
```

- 생성자 파라미터 `this.recordPhase,` 다음에 `this.uploadScanId,` 추가
- `toJson()`의 `'recordPhase': recordPhase,` 다음에 `'uploadScanId': uploadScanId,` 추가
- `fromJson()`의 `recordPhase: json['recordPhase'] as String?,` 다음에 `uploadScanId: json['uploadScanId'] as String?,` 추가

`lib/features/home/home_provider.dart`의 `updateSessionServerId` 메서드 다음에 추가:

```dart
  Future<void> updateSessionUploadScanId(
      String scanId, String uploadScanId) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].uploadScanId = uploadScanId;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }
```

Run: `flutter test test/models/scan_session_test.dart` → PASS

- [ ] **Step 4: ScanRepository**

`lib/repositories/scan_repository.dart` import에 추가:

```dart
import '../core/constants/api_constants.dart';
import '../core/constants/feature_flags.dart';
import '../services/batch_uploader.dart';
import '../services/poses_exporter.dart';
```

생성자와 필드를 교체:

```dart
class ScanRepository {
  final ApiService _api;
  final LocalStorageService _storage;
  final bool _useV2;

  ScanRepository({
    required ApiService api,
    LocalStorageService? storage,
    bool? useScanApiV2,
  })  : _api = api,
        _storage = storage ?? LocalStorageService(),
        _useV2 = useScanApiV2 ?? FeatureFlags.scanApiV2;
```

`createAndUploadScan`을 교체:

```dart
  /// 사진 N장 또는 영상 1개를 서버에 업로드하고 처리 작업 생성.
  /// video가 있으면 영상 모드, 없으면 사진 모드. 둘 다 비면 에러.
  /// 사진에 포즈가 있으면 poses.json을 만들어 함께 올린다.
  /// 전체 진행률(0.0~1.0)은 [onProgress], 사진 장수 진행은 [onPhotoProgress].
  /// 새 계약(scanApiV2)에서는 서버 scan_id가 생기면 [onScanCreated]로 알린다(이어 올리기용).
  /// 반환값은 상태 폴링에 쓰는 서버 ID.
  Future<String> createAndUploadScan({
    required ScanSession session,
    required List<Photo> photos,
    Video? video,
    void Function(double)? onProgress,
    void Function(int uploaded, int total)? onPhotoProgress,
    void Function(String scanId)? onScanCreated,
  }) async {
    if (video == null && photos.isEmpty) {
      throw Exception('업로드할 사진 또는 영상이 없습니다. 촬영을 먼저 진행해주세요.');
    }

    void report(double p) => onProgress?.call(p);
    report(0.0);

    final posesPath = video == null
        ? await PosesExporter.write(
            photos, await _storage.getScanDirectory(session.id))
        : null;
    final photoPaths = photos.map((p) => p.filePath).toList();

    if (_useV2 && video == null) {
      final id = await BatchUploader(api: _api).upload(
        existingScanId: session.uploadScanId,
        photoPaths: photoPaths,
        posesPath: posesPath,
        iterations: ApiConstants.defaultIterations,
        onScanCreated: onScanCreated,
        onProgress: (done, total) {
          onPhotoProgress?.call(done, total);
          report(total == 0 ? 0 : done / total);
        },
      );
      report(1.0);
      return id;
    }

    final jobId = video != null
        ? await _api.createJobFromVideo(
            videoPath: video.filePath,
            onProgress: (p) => report(p * 0.95),
          )
        : await _api.createJobFromPhotos(
            photoPaths: photoPaths,
            posesPath: posesPath,
            onProgress: (p) {
              report(p * 0.95);
              onPhotoProgress?.call(
                  (p * photoPaths.length).floor(), photoPaths.length);
            },
          );
    report(1.0);
    return jobId;
  }
```

- [ ] **Step 5: UploadProvider**

필드 `String _phaseLabel = '업로드 중';` 다음에 추가:

```dart
  int _uploadedPhotos = 0;
  int _totalPhotos = 0;
```

getter `String get phaseLabel => _phaseLabel;` 다음에 추가:

```dart
  int get uploadedPhotos => _uploadedPhotos;
  int get totalPhotos => _totalPhotos;

  /// 진행 문구: 사진이면 "업로드 45/120장", 영상이면 "업로드 중 37%".
  String get progressLabel => _totalPhotos > 0 && _phaseLabel == '업로드 중'
      ? '업로드 $_uploadedPhotos/$_totalPhotos장'
      : '$_phaseLabel ${(_uploadProgress * 100).toInt()}%';
```

`uploadToServer` 시그니처를 바꾼다:

```dart
  Future<String?> uploadToServer(
    String scanId,
    ScanSession session, {
    void Function(String uploadScanId)? onUploadScanCreated,
  }) async {
```

같은 메서드에서 `_phaseLabel = '업로드 중';` 첫 번째 설정 줄 다음에 추가:

```dart
    _uploadedPhotos = 0;
    _totalPhotos = _video == null ? _photos.length : 0;
```

`_repository.createAndUploadScan(...)` 호출을 교체:

```dart
      final serverId = await _repository.createAndUploadScan(
        session: session,
        photos: _photos,
        video: uploadVideo,
        onProgress: (progress) {
          _uploadProgress = progress;
          notifyListeners();
        },
        onPhotoProgress: (done, total) {
          _uploadedPhotos = done;
          _totalPhotos = total;
          notifyListeners();
        },
        onScanCreated: onUploadScanCreated,
      );
```

- [ ] **Step 6: UploadScreen**

`_startUpload`에서 `uploadToServer` 호출을 교체:

```dart
    final serverId = await uploadProvider.uploadToServer(
      widget.scanId,
      session,
      onUploadScanCreated: (id) =>
          homeProvider.updateSessionUploadScanId(widget.scanId, id),
    );
```

`build`의 `final canUpload = ...` 다음에 추가:

```dart
    final session = context.watch<HomeProvider>().getSession(widget.scanId);
    final interrupted = session?.uploadScanId != null &&
        !provider.isUploading &&
        session!.status != ScanStatus.processing &&
        session.status != ScanStatus.completed;
    final isPhotoSession = session?.captureMode == CaptureMode.photo;
```

`appBar: const GeckoAppBar(title: '미디어 검토'),`를 교체:

```dart
      appBar: GeckoAppBar(
        title: '미디어 검토',
        actions: [
          if (isPhotoSession && !provider.isUploading)
            TextButton.icon(
              onPressed: () =>
                  context.pushReplacement('/capture/${widget.scanId}'),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('더 찍기'),
            ),
        ],
      ),
```

업로드 진행 텍스트 `'${provider.phaseLabel}... ${(provider.uploadProgress * 100).toInt()}%'`를 `provider.progressLabel`로 바꾼다.

`// 업로드 에러` 블록 바로 앞에 추가:

```dart
                if (interrupted)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: GeckoColors.warning.withValues(alpha: 0.12),
                      borderRadius:
                          BorderRadius.circular(GeckoDimensions.radiusMd),
                    ),
                    child: const Row(children: [
                      Icon(Icons.cloud_off_outlined,
                          color: GeckoColors.warning, size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '업로드가 중단됐어요. 이어서 올릴 수 있어요.',
                          style: TextStyle(
                              fontSize: 13, color: GeckoColors.warning),
                        ),
                      ),
                    ]),
                  ),
```

업로드 버튼 문구를 교체:

```dart
                  text: provider.isUploading
                      ? '${provider.phaseLabel}...'
                      : interrupted
                          ? '이어서 올리기'
                          : '서버에 업로드',
```

`static const int minPhotosRequired = 20;`은 사진 세션 최소와 맞춰 `30`으로 바꾼다. import에 `import '../../models/capture_mode.dart';` 추가.

- [ ] **Step 7: 라우트 분기**

`lib/app.dart` import에 추가:

```dart
import 'features/capture/ar_capture_provider.dart';
import 'features/capture/ar_capture_screen.dart';
import 'models/capture_mode.dart';
```

(`HomeProvider` import가 없으면 `import 'features/home/home_provider.dart';`도 추가)

`/capture/:scanId` 라우트의 `builder`를 교체:

```dart
        builder: (context, state) {
          final scanId = state.pathParameters['scanId']!;
          final mode =
              context.read<HomeProvider>().getSession(scanId)?.captureMode ??
                  CaptureMode.photo;
          if (mode == CaptureMode.photo) {
            return ChangeNotifierProvider(
              create: (_) => ArCaptureProvider(),
              child: ArCaptureScreen(scanId: scanId),
            );
          }
          return ChangeNotifierProvider(
            create: (_) => CaptureProvider(),
            child: CaptureScreen(scanId: scanId),
          );
        },
```

- [ ] **Step 8: 공정 화면에 사진 촬영 진입점**

`lib/features/projects/project_stages_screen.dart`의 `_start3dScan` 바텀시트 `children:` 목록 맨 앞에 추가:

```dart
              ListTile(
                leading: const _SheetLeading(icon: Icons.camera_alt_outlined),
                title: const Text('사진 촬영 (권장)'),
                subtitle: const Text('걸어 다니면 자동으로 찍어요'),
                onTap: () => Navigator.pop(ctx, 'photo'),
              ),
```

`if (source == null || !context.mounted) return;` 다음, `final home = ...`과 `final scanName = ...` 선언 뒤, `if (source == 'camera')` 앞에 추가:

```dart
    if (source == 'photo') {
      final scanId = await home.createSession(
        scanName,
        CaptureMode.photo,
        projectId: projectId,
        stageId: stage.id,
        recordPhase: phase.name,
      );
      if (context.mounted) context.push('/capture/$scanId');
      return;
    }
```

- [ ] **Step 9: CaptureProvider·CaptureScreen을 영상 전용으로 축소**

`lib/features/capture/capture_provider.dart` 전체를 교체:

```dart
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/video.dart';
import '../../services/local_storage_service.dart';

/// 영상 촬영 전용. 사진 촬영은 ArCaptureProvider(ARCore)가 담당한다.
class CaptureProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();
  final Uuid _uuid = const Uuid();

  CameraController? _controller;
  bool _isInitialized = false;
  String? _errorMessage;
  String _scanId = '';
  Video? _video;
  bool _isRecording = false;
  DateTime? _recordingStartedAt;

  CameraController? get controller => _controller;
  bool get isInitialized => _isInitialized;
  String? get errorMessage => _errorMessage;
  Video? get video => _video;
  bool get hasVideo => _video != null;
  bool get isRecording => _isRecording;
  Duration get recordingElapsed => _recordingStartedAt == null
      ? Duration.zero
      : DateTime.now().difference(_recordingStartedAt!);

  Future<void> initialize(String scanId) async {
    _scanId = scanId;
    _errorMessage = null;
    _video = await _storage.loadVideo(scanId);

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _errorMessage = '사용 가능한 카메라가 없습니다';
        notifyListeners();
        return;
      }
      _controller = CameraController(
        cameras.first,
        ResolutionPreset.veryHigh,
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await _controller!.initialize();
      _isInitialized = true;
    } catch (e) {
      _errorMessage = '카메라 초기화 실패: $e';
      _isInitialized = false;
    }
    notifyListeners();
  }

  Future<void> startVideoRecording() async {
    if (_isRecording || _controller == null || !_isInitialized) return;
    try {
      await _controller!.startVideoRecording();
      _isRecording = true;
      _recordingStartedAt = DateTime.now();
      _errorMessage = null;
    } catch (e) {
      _errorMessage = '녹화 시작 실패: $e';
    }
    notifyListeners();
  }

  Future<void> stopVideoRecording() async {
    if (!_isRecording || _controller == null) return;
    try {
      final xFile = await _controller!.stopVideoRecording();
      final dir = await _storage.getScanDirectory(_scanId);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final destPath = '${dir.path}/video.mp4';
      await File(xFile.path).copy(destPath);
      final video = Video(
        id: _uuid.v4(),
        scanId: _scanId,
        filePath: destPath,
        capturedAt: DateTime.now(),
        durationMs: recordingElapsed.inMilliseconds,
      );
      _video = video;
      await _storage.saveVideo(_scanId, video);
    } catch (e) {
      _errorMessage = '녹화 중지 실패: $e';
    } finally {
      _isRecording = false;
      _recordingStartedAt = null;
    }
    notifyListeners();
  }

  Future<void> disposeCamera() async {
    final ctrl = _controller;
    _controller = null;
    _isInitialized = false;
    await ctrl?.dispose();
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    _isInitialized = false;
    super.dispose();
  }
}
```

`lib/features/capture/capture_screen.dart` 수정:
1. import에서 `'dart:io'`, `'../../models/capture_mode.dart'`, `'widgets/capture_button.dart'`, `'widgets/photo_counter.dart'`, `'widgets/shutter_mode_toggle.dart'`를 지운다. `'../home/home_provider.dart'`, `'widgets/camera_overlay.dart'`는 둔다.
2. `_resolveMode()` 메서드를 지운다.
3. `didChangeAppLifecycleState`의 `provider.initialize(widget.scanId, mode: _resolveMode());`를 `provider.initialize(widget.scanId);`로 바꾼다.
4. `_requestPermissions`를 교체:

```dart
  Future<void> _requestPermissions() async {
    final cameraPerm = await Permission.camera.request();
    if (!mounted) return;
    await Permission.microphone.request();
    if (!mounted) return;

    if (cameraPerm.isGranted) {
      context.read<CaptureProvider>().initialize(widget.scanId);
    } else if (cameraPerm.isPermanentlyDenied) {
      _showPermissionDeniedDialog();
    }
  }
```

5. `_onNextPressed`, `_onClosePressed`를 교체하고 `_onCapturePressed`를 지운다:

```dart
  void _onNextPressed() {
    final provider = context.read<CaptureProvider>();
    if (!provider.hasVideo) return;
    context
        .read<HomeProvider>()
        .updateSessionVideoPath(widget.scanId, provider.video!.filePath);
    context.push('/upload/${widget.scanId}');
  }

  void _onClosePressed() => context.pop();
```

6. `build`의 Stack children에서 `if (provider.hasReachedMax) Positioned(...)` 블록 전체를 지운다.
7. `_buildTopBar`의 `PhotoCounter(...)` 위젯을 다음으로 바꾼다:

```dart
            const Text(
              '영상 촬영',
              style: TextStyle(
                color: GeckoColors.glassText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
```

8. `_buildBottomControls`의 `child: isVideo ? _buildVideoControls(provider) : _buildPhotoControls(provider),`를 `child: _buildVideoControls(provider),`로 바꾸고 `final isVideo = ...` 줄을 지운다.
9. `_buildPhotoControls`, `_buildThumbnail` 메서드를 지운다.
10. `_buildCameraPreview`의 재시도 버튼 `provider.initialize(widget.scanId)`는 그대로 둔다.

파일 삭제:

```bash
git rm lib/features/capture/widgets/capture_button.dart lib/features/capture/widgets/photo_counter.dart lib/features/capture/widgets/shutter_mode_toggle.dart lib/models/photo_shutter_mode.dart
```

- [ ] **Step 10: Analyze + 전체 테스트**

Run: `flutter analyze && flutter test`
Expected: No issues found, 전부 PASS. `photo_shutter_mode` 등 지운 심볼 참조 에러가 남으면 해당 줄을 지운다.

- [ ] **Step 11: Commit**

```bash
git add -A lib test
git commit -m "feat: 사진 촬영 진입점·AR 화면 라우팅·업로드 이어 올리기 연결, 기존 촬영은 영상 전용으로 정리"
```

---

### Task 10: 빌드 검증 + 실기기 체크리스트

**Files:**
- Create: `docs/AR_CAPTURE_TEST_CHECKLIST_KR.md`

- [ ] **Step 1: 릴리스 빌드**

Run: `flutter build apk --release --no-tree-shake-icons`
Expected: `✓ Built build/app/outputs/flutter-apk/app-release.apk`. R8 에러로 ARCore 클래스가 빠지면 `android/app/proguard-rules.pro`에 `-keep class com.google.ar.** { *; }`를 추가하고 다시 빌드한다.

- [ ] **Step 2: 실기기 체크리스트 문서 작성**

```markdown
# AR 사진 촬영 실기기 체크리스트

기기: SM-S906N (arm64). 설치는 데이터 보존을 위해 `adb install -r`로 한다.

| # | 항목 | 방법 | 기대 결과 |
|---|---|---|---|
| 1 | 진입 | 현장 → 공정 → 3D 스캔 → 시점 → "사진 촬영 (권장)" | 사전 안내 시트가 뜬다 (처음 1회) |
| 2 | 공간 인식 | 폰을 좌우로 천천히 움직임 | 3초 안에 안내가 사라지고 진동 1회 |
| 3 | 자동 셔터 | 천천히 옆으로 걸음 | 약 25cm마다 진동 + 가장자리 플래시 + 카운터 증가 |
| 4 | 제자리 회전 | 제자리에서 한 바퀴 돔 | 5장 이내로 찍힌 뒤 "제자리에서 돌지 말고…" 배너 |
| 5 | 빠른 이동 | 폰을 빠르게 휘두름 | "조금 더 천천히…" 배너, 촬영 안 됨 |
| 6 | 어두움 | 조명 끔 | "너무 어두워요…" 배너 |
| 7 | 미니맵 | 방을 한 바퀴 돎 | 점이 궤적을 그리고, 시작점 복귀 시 "한 바퀴 완료" 칩 |
| 8 | 해상도·intrinsics | 찍은 사진을 PC로 옮겨 확인 (`adb pull`) | 가로 방향 JPEG, 1920x1080 수준. poses.json의 fx가 폭의 0.6~1.0배 |
| 9 | 스케일 | 줄자로 1m 걷고 첫 샷·마지막 샷 position 차이 | 1m ± 5cm |
| 10 | 백그라운드 복귀 | 홈 버튼 → 앱 복귀 | 프리뷰 재개, 이후 샷 segment +1 |
| 11 | 나가기 보호 | 촬영 중 뒤로가기 | "N장은 저장됩니다" 다이얼로그 |
| 12 | 이어 찍기 | 나갔다가 같은 스캔 다시 촬영 | 번호가 이어지고 기존 사진 유지 |
| 13 | 업로드 | 30장 이상 → 완료 → 업로드 | "업로드 N/M장" 진행, 처리 화면으로 이동 |
| 14 | 미지원 안내 | (ARCore 미지원 기기가 있으면) 사진 촬영 진입 | 미지원 안내 화면 |
| 15 | 영상 촬영 회귀 | "영상 촬영" 선택 | 기존대로 녹화·업로드 동작 |

조정이 필요한 값: `ShotTriggerConfig`(lib/services/ar_capture/shot_trigger.dart), 선명도 기준 `ArCaptureProvider.minSharpness`(기본 60), 밝기 기준 `minLight`(기본 0.15).
```

- [ ] **Step 3: 최종 검증**

Run: `flutter analyze && flutter test`
Expected: No issues found, 전부 PASS

- [ ] **Step 4: Commit**

```bash
git add docs/AR_CAPTURE_TEST_CHECKLIST_KR.md android/app/proguard-rules.pro
git commit -m "docs: AR 사진 촬영 실기기 체크리스트"
```
