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
        child: Text(
          '이 플랫폼은 아직 지원하지 않아요',
          style: TextStyle(color: GeckoColors.glassText),
        ),
      );
    }
    return PlatformViewLink(
      viewType: viewType,
      surfaceFactory:
          (context, controller) => AndroidViewSurface(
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
