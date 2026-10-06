/// 서버 학습 옵션. 서버 gs_docker 업로드 폼 필드와 이름을 맞춘다
/// (server/api/main.py: iterations, strategy, cap_max, clean, align, fast_matching, exposure_fix, depth_loss).
class TrainingOptions {
  final int iterations;

  /// 'mcmc' | 'default'
  final String strategy;
  final int capMax;
  final bool clean;
  final bool align;
  final bool fastMatching;
  final bool exposureFix;
  final bool depthLoss;

  const TrainingOptions({
    required this.iterations,
    this.strategy = 'mcmc',
    required this.capMax,
    this.clean = true,
    this.align = true,
    this.fastMatching = false,
    this.exposureFix = false,
    this.depthLoss = false,
  });

  TrainingOptions copyWith({int? iterations, String? strategy, int? capMax}) => TrainingOptions(
        iterations: iterations ?? this.iterations,
        strategy: strategy ?? this.strategy,
        capMax: capMax ?? this.capMax,
        clean: clean,
        align: align,
        fastMatching: fastMatching,
        exposureFix: exposureFix,
        depthLoss: depthLoss,
      );

  /// multipart 폼 필드(문자열). 서버가 모르는 필드는 무시한다.
  Map<String, String> toFields() => {
        'iterations': '$iterations',
        'strategy': strategy,
        'cap_max': '$capMax',
        'clean': '$clean',
        'align': '$align',
        'fast_matching': '$fastMatching',
        'exposure_fix': '$exposureFix',
        'depth_loss': '$depthLoss',
      };
}

/// 업로드 전에 고르는 품질 3단계 (2026-10 회의 표).
enum TrainingPreset {
  fast('빠름', '빨리 결과 확인', TrainingOptions(
    iterations: 7000,
    capMax: 300000,
    fastMatching: true,
  )),
  standard('기본', '대부분 이걸로 충분해요', TrainingOptions(
    iterations: 15000,
    capMax: 500000,
  )),
  quality('고품질', '오래 걸리지만 가장 선명', TrainingOptions(
    iterations: 30000,
    capMax: 1000000,
    exposureFix: true,
    depthLoss: true,
  ));

  const TrainingPreset(this.label, this.description, this.options);

  final String label;
  final String description;
  final TrainingOptions options;
}
