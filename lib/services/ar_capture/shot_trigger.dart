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
  int? _lastAttemptNs;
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

    // 탈락한 시도도 최소 간격을 지킨다 — 흐림이 계속될 때 초당 10회 재촬영(발열) 방지.
    final attempt = _lastAttemptNs;
    if (attempt != null && e.timestampNs - attempt < config.minIntervalNs) {
      return TriggerDecision(false, _idle);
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
    _lastAttemptNs = timestampNs;
    _loopStart ??= position;
    _lastRejected = false;
  }

  /// 흐림 등으로 샷이 버려졌을 때. [timestampNs]부터 최소 간격 동안 재시도하지 않는다.
  void recordRejected(int timestampNs) {
    _lastRejected = true;
    _lastAttemptNs = timestampNs;
  }

  /// 한 바퀴 완료를 한 번만 true로 돌려준다.
  bool consumeLoopCompleted() {
    final v = _loopPending;
    _loopPending = false;
    return v;
  }

  void _resetWorld() {
    _lastShot = null;
    _lastAttemptNs = null;
    _moveAnchor = null;
    _rotSinceMove = 0;
    _travel = 0;
    _loopStart = null;
    _loopDone = false;
    _loopPending = false;
  }
}
