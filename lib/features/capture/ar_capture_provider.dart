// lib/features/capture/ar_capture_provider.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../models/capture_pose.dart';
import '../../models/photo.dart';
import '../../services/ar_capture/ar_capture_channel.dart';
import '../../services/ar_capture/ar_pose_event.dart';
import '../../services/ar_capture/coverage_event.dart';
import '../../services/ar_capture/coverage_model.dart';
import '../../services/ar_capture/paint_event.dart';
import '../../services/ar_capture/room_model.dart';
import '../../services/ar_capture/pose_math.dart';
import '../../services/ar_capture/shot_trigger.dart';
import '../../services/ar_capture/station_plan.dart';
import '../../services/local_storage_service.dart';

/// 촬영 단계: 공간 인식(사진 없음) → 촬영(벽·바닥 빨간 칠을 지우며, 서 있는 자리에서 팔로 옮겨 찍기).
/// 설계: docs/superpowers/specs/2026-09-28-anchored-paint-design.md
enum CaptureStage { scanning, free }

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
    bool scanFirst = true,
  }) : _api = api ?? MethodChannelArCaptureApi(),
       _storage = storage ?? LocalStorageService(),
       _trigger = trigger ?? ShotTrigger(),
       _stage = scanFirst ? CaptureStage.scanning : CaptureStage.free;

  static const int minPhotos = 30;
  static const int recommendedPhotos = 120;
  static const int maxPhotos = 250;

  /// 멈춘 순간 연속 프레임 수 — 네이티브가 가장 선명한 1장만 저장한다.
  static const int burstFrames = 3;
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
  bool _suspended = false;
  bool _loopCompleted = false;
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
  Directory? _dir;
  StreamSubscription<ArPoseEvent>? _poseSub;
  StreamSubscription<String>? _errSub;
  StreamSubscription<CoverageFrame>? _coverageSub;
  final CoverageModel _coverage = CoverageModel();
  CoverageFrame? _lastCoverage;
  List<int> _coverageLevels = const [];
  StreamSubscription<PaintStats>? _paintSub;
  PaintStats? _paintStats;
  PaintMode? _paintMode;
  bool _disposed = false;

  ArCapturePhase get phase => _phase;
  CaptureFeedback get feedback => _feedback;
  bool get isPaused => _paused;
  List<Photo> get photos => List.unmodifiable(_photos);
  int get photoCount => _photos.length;
  bool get canFinish => _photos.length >= minPhotos;
  bool get hasReachedMax => _photos.length >= maxPhotos;

  /// 방을 한 바퀴 돌았거나 벽·바닥을 70% 이상 채웠는지. 완료 전 확인에 쓴다.
  bool get hasCompletedLoop =>
      _loopCompleted ||
      (paintStats?.ratio ?? 0) >= 0.7 ||
      (_plan != null && _plan!.progress >= 0.85);

  // ───── 공간 인식 ─────
  CaptureStage _stage;
  final RoomModel _room = RoomModel();
  StreamSubscription<ArPlaneSet>? _planeSub;
  ArPlaneSet? _lastPlanes;
  int? _scanStartNs;
  int? _floorFoundNs;
  int? _readyNs;

  CaptureStage get stage => _stage;
  Float32List? get viewProj => _last?.viewProj;
  double get cameraY => _last?.position[1] ?? 1.4;
  ArPlaneSet? get planes => _lastPlanes;
  bool get floorFound => _room.floorY != null;
  double? get floorY => _room.floorY;
  RoomOutline? get roomOutline => _room.outline;

  // ───── 모서리 찍기(공간 인식) ─────
  List<List<double>> get corners => _room.manualCorners;
  bool get hasManualRoom => _room.hasManualRoom;
  bool _hitBusy = false;

  /// 화면 가운데가 가리키는 바닥 위 지점을 방 모서리로 추가한다. 찍혔으면 true.
  Future<bool> addCornerAtCenter() async {
    if (_hitBusy || _stage != CaptureStage.scanning) return false;
    final fy = _room.floorY;
    if (fy == null) return false;
    _hitBusy = true;
    try {
      final hit = await _api.hitTest(0.5, 0.5);
      if (hit == null) return false;
      // 모서리는 바닥과 벽이 만나는 곳 — XZ 만 쓰고 높이는 바닥으로
      final ok = _room.addCorner([hit.position[0], hit.position[2]]);
      if (ok) {
        HapticFeedback.lightImpact();
        await _syncRoom();
        _notify();
      }
      return ok;
    } catch (_) {
      return false;
    } finally {
      _hitBusy = false;
    }
  }

  Future<void> undoCorner() async {
    _room.removeLastCorner();
    await _syncRoom();
    _notify();
  }

  Future<void> clearCorners() async {
    _room.clearCorners();
    await _syncRoom();
    _notify();
  }

  /// 찍은 벽을 네이티브 칠하기에 알린다(2개 이상이면 벽, 아니면 자동)
  Future<void> _syncRoom() async {
    final walls = _room.manualCorners.length >= 2 ? _room.manualWalls : const <List<double>>[];
    try {
      await _api.setRoom(_room.manualAngle ?? 0, walls);
    } catch (_) {}
  }

  /// 청사진용: 깊이로 본 바닥 칸·벽 칸 [x, z]
  List<List<double>> get floorCellsXZ => _room.floorCellsXZ;
  List<List<double>> get wallCellsXZ => _room.wallCellsXZ;
  double get roomAngle => _room.displayAngle;
  bool get roomReady => _room.ready;
  int get wallSides => _room.outline?.wallSides ?? 0;

  double? _secondsSince(int? fromNs, int? toNs) =>
      (fromNs == null || toNs == null) ? null : (toNs - fromNs) / 1e9;

  /// 공간 인식 경과 시간(초)
  double get scanSeconds =>
      _secondsSince(_scanStartNs, _last?.timestampNs) ?? 0;

  /// 바닥·준비 완료까지 걸린 시간(초) — 실기기 인식 속도 확인용
  double? get floorSeconds => _secondsSince(_scanStartNs, _floorFoundNs);
  double? get readySeconds => _secondsSince(_scanStartNs, _readyNs);

  /// 공간 인식을 끝내고 촬영을 시작한다. 갈 수 있는 곳 아무 데서나
  /// 빨간 곳을 보며 휴대폰을 옆으로 옮기면 멈출 때마다 찍힌다.
  void startCapture() {
    _stage = CaptureStage.free;
    _trigger.disarmManual();
    _syncPaint();
    _startStationPlan();
    _notify();
  }

  // ───── 둘레 자리 촬영(모서리를 찍었을 때) ─────
  StationPlan? _plan;
  StationStatus? _stationStatus;

  StationPlan? get stationPlan => _plan;
  StationStatus? get stationStatus => _stationStatus;

  void _startStationPlan() {
    final fy = _room.floorY;
    if (!_room.hasManualRoom || fy == null) {
      _plan = null;
      return;
    }
    final p = StationPlan.fromCorners(_room.manualCorners, fy);
    if (p == null) {
      _plan = null;
      return;
    }
    // 이미 찍은 사진(같은 세그먼트) 반영
    for (final photo in _photos) {
      final pose = photo.pose;
      if (pose != null && pose.segment == _currentSegment) p.addPhoto(pose.position, pose.rotation);
    }
    _plan = p;
  }

  /// 가구 등으로 못 가는 자리 건너뛰기
  void skipStation() {
    final s = _stationStatus?.station;
    if (s == null || _plan == null) return;
    _plan!.skip(s.id);
    final e = _last;
    if (e != null) _stationStatus = _plan!.evaluate(e.position, e.rotation);
    _notify();
  }

  void _onPlanes(ArPlaneSet raw) {
    final s = raw.withSegment(raw.segment + _segmentOffset);
    if (s.segment != _currentSegment) return;
    _lastPlanes = s;
    _room.updatePlanes(s.planes);
    _markScanProgress();
    _notify();
  }

  void _markScanProgress() {
    final ts = _last?.timestampNs;
    if (ts == null) return;
    if (_floorFoundNs == null && _room.floorY != null) _floorFoundNs = ts;
    if (_readyNs == null && _room.ready) _readyNs = ts;
  }

  String? get errorMessage => _errorMessage;

  /// 샷이 저장될 때마다 1씩 증가 — 화면 플래시 트리거.
  int get shotFlashTick => _shotFlashTick;

  bool get showLoopHint =>
      _last != null && _last!.timestampNs < _loopHintUntilNs;

  int get _currentSegment => _last?.segment ?? _segmentOffset;

  /// 지금 화면의 커버리지 샘플과 칸별 단계(−1 없음, 0 빨강, 1 노랑, 2 투명).
  CoverageFrame? get coverageFrame => _lastCoverage;
  List<int> get coverageLevels => _coverageLevels;

  /// 벽·바닥 칠하기 칸 수(현재 segment). 없으면 null.
  PaintStats? get paintStats {
    final s = _paintStats;
    return (s != null && s.segment == _currentSegment && s.total > 0)
        ? s
        : null;
  }

  /// 채움 % 를 보여줄 자료가 있는지
  bool get hasFillData => paintStats != null || _lastCoverage != null;

  /// 칠한 벽·바닥 중 각도가 다른 2장 이상 찍힌 비율(%).
  /// 칠하기 칸이 아직 없으면 깊이로 비춘 표면 기준.
  int get fillPercent {
    final s = paintStats;
    final ratio = s != null ? s.ratio : _coverage.fillRatio(_currentSegment);
    return (ratio * 100).round();
  }

  /// 현재 segment에서 찍은 샷 위치(XZ). 미니맵용.
  List<List<double>> get trajectoryXZ => [
    for (final p in _photos)
      if (p.pose != null && p.pose!.segment == _currentSegment)
        [p.pose!.position[0], p.pose!.position[2]],
  ];

  List<double>? get currentXZ =>
      _last == null ? null : [_last!.position[0], _last!.position[2]];

  List<double>? get headingXZ =>
      _last == null ? null : forwardXZ(_last!.rotation);

  Future<void> start(String scanId) async {
    _scanId = scanId;
    await _poseSub?.cancel();
    await _errSub?.cancel();
    await _coverageSub?.cancel();
    await _planeSub?.cancel();
    await _paintSub?.cancel();
    _photos = await _storage.loadPhotos(scanId);
    _computeResumeState();
    // 저장 폴더는 시작할 때 한 번만 확인한다(촬영마다 파일 IO를 줄임).
    final dir = await _storage.getScanDirectory(scanId);
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    // 목록(JSON)에 없는 파일이 폴더에 남아 있어도 번호가 겹치지 않게 한다.
    // (삭제 후 같은 이름 재사용 시 이어 올리기가 새 사진을 건너뛰는 문제 방지)
    await for (final f in dir.list()) {
      final m = _photoIndex.firstMatch(f.path);
      if (m != null) {
        _nextIndex = math.max(_nextIndex, int.parse(m.group(1)!) + 1);
      }
    }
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

  /// 안내 시트·확인 다이얼로그가 떠 있는 동안 자동 셔터를 멈춘다.
  /// 사용자 일시정지(togglePause)와 별개이며 start()가 초기화하지 않는다.
  void setSuspended(bool value) {
    _suspended = value;
    _notify();
  }

  void togglePause() {
    _paused = !_paused;
    _feedback = _paused ? CaptureFeedback.paused : CaptureFeedback.ok;
    _notify();
  }

  Future<void> manualCapture() async {
    if (_phase != ArCapturePhase.capturing || hasReachedMax || _suspended) {
      return;
    }
    // 바로 찍지 않고, 사용자가 멈추는 순간 찍는다(흐림 방지).
    _trigger.armManual();
    _feedback = CaptureFeedback.holdStill;
    _notify();
  }

  void _beginSession() {
    _phase = ArCapturePhase.initializing;
    _feedback = CaptureFeedback.initializing;
    _poseSub = _api.poseEvents.listen(_onPose);
    _coverageSub = _api.coverageEvents.listen(_onCoverage);
    _planeSub = _api.planeEvents.listen(_onPlanes);
    _paintSub = _api.paintEvents.listen(_onPaint);
    _paintMode = null;
    _syncPaint();
    _errSub = _api.sessionErrors.listen((m) {
      _phase = ArCapturePhase.error;
      _errorMessage = '카메라를 시작하지 못했어요: $m';
      _notify();
    });
  }

  void _onPaint(PaintStats raw) {
    _paintStats = raw.withSegment(raw.segment + _segmentOffset);
    _notify();
  }

  /// 단계에 맞춰 네이티브 칠하기를 바꾼다: 공간 인식 = 파랑, 촬영 = 빨강/노랑.
  void _syncPaint() {
    final mode =
        _stage == CaptureStage.scanning ? PaintMode.scan : PaintMode.coverage;
    if (mode == _paintMode) return;
    _paintMode = mode;
    unawaited(_api.setPaint(mode).catchError((Object _) {}));
  }

  void _onCoverage(CoverageFrame raw) {
    final f = raw.withSegment(raw.segment + _segmentOffset);
    _lastCoverage = f;
    _coverage.addSurface(f);
    _room.addDepthPoints(f);
    _markScanProgress();
    _coverageLevels = _coverage.levels(f);
    _notify();
  }

  /// 저장된 사진을 커버리지에 반영. 그 순간의 깊이 격자가 있으면 가림 검사에 쓴다
  /// (멈춰서 찍으므로 직전 0.5초 안의 샘플은 같은 장면).
  void _addCoverageView(ArCaptureResult r, int segment) {
    final c = _lastCoverage;
    final depth =
        (c != null &&
                c.segment == segment &&
                (c.timestampNs - r.timestampNs).abs() < 500000000)
            ? c.depth
            : null;
    _coverage.addView(
      CoverageView(
        position: r.position,
        rotation: r.rotation,
        fx: r.fx,
        fy: r.fy,
        cx: r.cx,
        cy: r.cy,
        width: r.width,
        height: r.height,
        depth: depth,
        segment: segment,
      ),
    );
    if (c != null) _coverageLevels = _coverage.levels(c);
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
    _resumedPhotoCount = _photos.length;
  }

  int _resumedPhotoCount = 0;

  /// 이어 찍기로 들어왔을 때 이전에 찍어 둔 사진 수(0이면 새 촬영)
  int get resumedPhotoCount => _resumedPhotoCount;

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
    _scanStartNs ??= e.timestampNs;

    if (_stage == CaptureStage.free && _plan != null) {
      _stationStatus = _plan!.evaluate(e.position, e.rotation);
    }
    final d = _trigger.evaluate(e);
    if (_trigger.consumeLoopCompleted()) {
      _loopHintUntilNs = e.timestampNs + _loopHintNs;
      _loopCompleted = true;
    }
    if (hasReachedMax) {
      _feedback = CaptureFeedback.maxReached;
    } else if (_paused) {
      _feedback = CaptureFeedback.paused;
    } else if (_suspended) {
      _feedback = d.feedback;
    } else {
      _feedback = d.feedback;
      if (d.shoot && !_busy && _stage != CaptureStage.scanning) {
        unawaited(_shoot());
      }
    }
    _notify();
  }

  Future<void> _shoot() async {
    final dir = _dir;
    if (_busy || dir == null) return;
    _busy = true;
    try {
      final path =
          '${dir.path}/photo_${_nextIndex.toString().padLeft(3, '0')}.jpg';
      final r = await _api.capture(path, burst: burstFrames);
      _failures = 0;
      _errorMessage = null;
      if (r.sharpness < minSharpness) {
        final f = File(r.path);
        if (await f.exists()) await f.delete();
        _trigger.recordRejected(r.timestampNs);
        return;
      }
      _photos.add(
        Photo(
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
        ),
      );
      _nextIndex++;
      _addCoverageView(r, r.segment + _segmentOffset);
      await _storage.savePhotos(_scanId, _photos);
      // 촬영 흐름을 늦추지 않게 기다리지 않는다
      unawaited(_saveRoom(dir));
      final pose = _photos.last.pose;
      if (pose != null) _plan?.addPhoto(pose.position, pose.rotation);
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

  /// 뷰어 걷기 충돌용 room.json 을 스캔 폴더에 쓴다(촬영할 때마다 최신으로).
  Future<void> _saveRoom(Directory dir) async {
    final json = _room.toRoomJson(_currentSegment);
    if (json == null) return;
    try {
      await File('${dir.path}/room.json').writeAsString(jsonEncode(json));
    } catch (_) {}
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poseSub?.cancel();
    _errSub?.cancel();
    _coverageSub?.cancel();
    _planeSub?.cancel();
    _paintSub?.cancel();
    unawaited(_api.setPaint(PaintMode.off).catchError((Object _) {}));
    super.dispose();
  }
}
