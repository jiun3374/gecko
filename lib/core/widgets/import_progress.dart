import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_dimensions.dart';

/// 갤러리 가져오기처럼 몇 초 걸리는 작업 동안 띄우는 진행 창(닫기 불가).
/// [update]로 문구·진행률을 바꾸고, 끝나면 [close].
class ImportProgress {
  ImportProgress._(this._navigator);

  final NavigatorState _navigator;
  final _state = ValueNotifier<({String message, double? value})>(
      (message: '불러오는 중...', value: null));
  bool _open = true;

  static ImportProgress show(BuildContext context, {String message = '불러오는 중...'}) {
    final p = ImportProgress._(Navigator.of(context, rootNavigator: true));
    p._state.value = (message: message, value: null);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Dialog(
          child: Padding(
            padding: const EdgeInsets.all(GeckoDimensions.lg),
            child: ValueListenableBuilder(
              valueListenable: p._state,
              builder: (ctx, s, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(
                      value: s.value,
                      strokeWidth: 3.5,
                      color: GeckoColors.secondary,
                    ),
                  ),
                  const SizedBox(height: GeckoDimensions.md),
                  Text(s.message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  if (s.value != null) ...[
                    const SizedBox(height: GeckoDimensions.sm),
                    Text('${(s.value! * 100).round()}%',
                        style: const TextStyle(fontSize: 12, color: GeckoColors.textSecondary)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return p;
  }

  void update(String message, {double? value}) {
    if (_open) _state.value = (message: message, value: value);
  }

  void close() {
    if (!_open) return;
    _open = false;
    _navigator.pop();
  }
}
