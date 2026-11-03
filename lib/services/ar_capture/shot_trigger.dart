// lib/services/ar_capture/shot_trigger.dart
import 'ar_pose_event.dart';
import 'pose_math.dart';

/// 촬영 화면 피드백. 우선순위: trackingLost(Long) > tooDark > tooFast >
/// rotatingInPlace > holdStill > lowTexture > blurry > ok.
/// paused/maxReached/initializing은 Provider가 쓴다.
enum CaptureFeedback {
  initializing,
  ok,
  trackingLost,
  trackingLostLong,
  tooDark,
  tooFast,
  rotatingInPlace,
  holdStill,
  lowTexture,
  blurry,
  paused,
  maxReached,
}

class ShotTriggerConfig {
  /// 이미 찍은 **모든** 샷과 이만큼 떨어져 있거나(팔로 한 뼘) 각도가 다르면 새 자리.
  /// 걷지 않고 팔을 옆으로 옮기며 찍게 하려고 12cm. 되돌아와도 같은 자리는 다시 안 찍는다.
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

  /// 멈춤 판정: 최근 [stableWindowNs] 동안 회전 < [stableAngleDeg], 이동 < [stableDistanceM].
  /// 0.2초·0.6° = 초당 3° — 노출 1/30초·초점 1450px에서 흐림 약 2.5px.
  final int stableWindowNs;
  final double stableAngleDeg;
  final double stableDistanceM;

  /// 추적 특징점이 이보다 적으면 무늬 없는 면 경고(촬영은 막지 않음).
  final int minFeatures;

  const ShotTriggerConfig({
    this.triggerDistanceM = 0.12,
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
    this.stableWindowNs = 200000000,
    this.stableAngleDeg = 0.6,
    this.stableDistanceM = 0.01,
    this.minFeatures = 40,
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
  final List<_Shot> _shots = [];
  List<double>? _moveAnchor;
  double _rotSinceMove = 0;
  double _travel = 0;
  List<double>? _loopStart;
  bool _loopDone = false;
  bool _loopPending = false;
  bool _lastRejected = false;
  int? _lastAttemptNs;
  int? _lostSinceNs;
  bool _manualArmed = false;
  final List<ArPoseEvent> _history = [];
  static const int _historyNs = 500000000;

  /// false면 거리·각도 자동 트리거를 끈다(계획 촬영: 표적에 맞을 때만 armManual).
  bool autoTrigger = true;

  /// 수동 셔터: 위치 조건을 무시하고, 멈추는 순간 한 장 찍는다.
  void armManual() => _manualArmed = true;

  /// 예약된 수동 셔터 취소(표적에서 벗어남).
  void disarmManual() => _manualArmed = false;

  TriggerDecision evaluate(ArPoseEvent e) {
    final prev = _prev;
    _prev = e;
    if (prev != null && prev.segment != e.segment) _resetWorld();
    final p =
        (prev != null && prev.segment == e.segment && prev.isTracking)
            ? prev
            : null;

    if (!e.isTracking) {
      _history.clear();
      _lostSinceNs ??= e.timestampNs;
      final long = e.timestampNs - _lostSinceNs! >= config.trackingLostLongNs;
      return TriggerDecision(
        false,
        long ? CaptureFeedback.trackingLostLong : CaptureFeedback.trackingLost,
      );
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
        tooFast =
            step / dt > config.maxLinearSpeed ||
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

    _history.add(e);
    _history.removeWhere((h) => e.timestampNs - h.timestampNs > _historyNs);

    // 탈락한 시도도 최소 간격을 지킨다 — 흐림이 계속될 때 재촬영 폭주(발열) 방지.
    final attempt = _lastAttemptNs;
    if (attempt != null && e.timestampNs - attempt < config.minIntervalNs) {
      return TriggerDecision(false, _idleFor(e));
    }
    if (!_wantsShot(e)) return TriggerDecision(false, _idleFor(e));
    // 찍을 위치에 왔다 — 멈출 때까지 기다린다(움직이며 찍으면 흐림).
    if (!_isStable(e)) {
      return const TriggerDecision(false, CaptureFeedback.holdStill);
    }
    return TriggerDecision(true, _idleFor(e));
  }

  bool _wantsShot(ArPoseEvent e) {
    if (_manualArmed) return true;
    if (!autoTrigger) return false;
    // 가까우면서 방향도 비슷한 샷이 하나라도 있으면 이미 찍은 자리
    for (final s in _shots) {
      if (distance3(s.position, e.position) < config.triggerDistanceM &&
          quatAngleDeg(s.rotation, e.rotation) < config.triggerAngleDeg) {
        return false;
      }
    }
    return true;
  }

  /// 최근 창(0.2초) 안의 모든 자세가 지금 자세와 거의 같고, 창의 80% 이상을 덮으면 멈춤.
  bool _isStable(ArPoseEvent e) {
    final window = config.stableWindowNs;
    var covered = false;
    for (final h in _history) {
      final age = e.timestampNs - h.timestampNs;
      if (age > window) continue;
      if (distance3(h.position, e.position) >= config.stableDistanceM ||
          quatAngleDeg(h.rotation, e.rotation) >= config.stableAngleDeg) {
        return false;
      }
      if (age >= window * 0.8) covered = true;
    }
    return covered;
  }

  CaptureFeedback _idleFor(ArPoseEvent e) {
    final f = e.featureCount;
    if (f != null && f < config.minFeatures) return CaptureFeedback.lowTexture;
    return _idle;
  }

  CaptureFeedback get _idle =>
      _lastRejected ? CaptureFeedback.blurry : CaptureFeedback.ok;

  void recordShot({
    required List<double> position,
    required List<double> rotation,
    required int timestampNs,
  }) {
    _shots.add(_Shot(position, rotation, timestampNs));
    _lastAttemptNs = timestampNs;
    _loopStart ??= position;
    _lastRejected = false;
    _manualArmed = false;
  }

  /// 흐림 등으로 샷이 버려졌을 때. [timestampNs]부터 최소 간격 동안 재시도하지 않는다.
  void recordRejected(int timestampNs) {
    _lastRejected = true;
    _lastAttemptNs = timestampNs;
    _manualArmed = false;
  }

  /// 한 바퀴 완료를 한 번만 true로 돌려준다.
  bool consumeLoopCompleted() {
    final v = _loopPending;
    _loopPending = false;
    return v;
  }

  void _resetWorld() {
    _history.clear();
    _shots.clear();
    _lastAttemptNs = null;
    _moveAnchor = null;
    _rotSinceMove = 0;
    _travel = 0;
    _loopStart = null;
    _loopDone = false;
    _loopPending = false;
  }
}
