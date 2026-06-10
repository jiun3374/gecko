import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../models/record_phase.dart';
import '../../models/record_type.dart';
import '../../models/site_record.dart';
import 'project_provider.dart';

/// 비교(Compare) 화면 — 같은 현장의 시공 전 ↔ 후 사진을 좌우 슬라이더로 겹쳐 비교.
/// (phase 태그 기반. 3D 동기화 비교는 추후)
class ProjectCompareScreen extends StatefulWidget {
  final String projectId;

  const ProjectCompareScreen({super.key, required this.projectId});

  @override
  State<ProjectCompareScreen> createState() => _ProjectCompareScreenState();
}

class _ProjectCompareScreenState extends State<ProjectCompareScreen> {
  SiteRecord? _left;
  SiteRecord? _right;
  bool _initialized = false;

  List<SiteRecord> _photoRecords(ProjectProvider provider) {
    final project = provider.getProject(widget.projectId);
    if (project == null) return [];
    return project.allRecords
        .where((r) =>
            r.type == RecordType.photo &&
            r.filePath != null &&
            File(r.filePath!).existsSync())
        .toList();
  }

  void _initSelection(List<SiteRecord> photos) {
    if (_initialized || photos.isEmpty) return;
    _initialized = true;
    _left = photos.firstWhere(
      (r) => r.phase == RecordPhase.before,
      orElse: () => photos.first,
    );
    _right = photos.firstWhere(
      (r) => r.phase == RecordPhase.after,
      orElse: () => photos.last,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final photos = _photoRecords(provider);
    _initSelection(photos);

    return Scaffold(
      appBar: const GeckoAppBar(title: '비교'),
      body: photos.length < 2
          ? const _NeedMorePhotos()
          : Column(
              children: [
                Expanded(
                  child: (_left != null && _right != null)
                      ? _BeforeAfterSlider(
                          before: File(_left!.filePath!),
                          after: File(_right!.filePath!),
                        )
                      : const Center(child: Text('사진 두 장을 선택하세요')),
                ),
                _SelectorBar(
                  photos: photos,
                  left: _left,
                  right: _right,
                  onPick: (side) => _pick(photos, side),
                ),
              ],
            ),
    );
  }

  Future<void> _pick(List<SiteRecord> photos, _Side side) async {
    final picked = await showModalBottomSheet<SiteRecord>(
      context: context,
      builder: (ctx) => _PhotoPickerSheet(photos: photos),
    );
    if (picked == null) return;
    setState(() {
      if (side == _Side.left) {
        _left = picked;
      } else {
        _right = picked;
      }
    });
  }
}

enum _Side { left, right }

// ══════════════════════════════════════════════════════════════════════
// Before/After 슬라이더
// ══════════════════════════════════════════════════════════════════════

class _BeforeAfterSlider extends StatefulWidget {
  final File before;
  final File after;

  const _BeforeAfterSlider({required this.before, required this.after});

  @override
  State<_BeforeAfterSlider> createState() => _BeforeAfterSliderState();
}

class _BeforeAfterSliderState extends State<_BeforeAfterSlider> {
  double _pos = 0.5; // 0.0~1.0 (구분선 위치)

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          onHorizontalDragUpdate: (d) {
            setState(() {
              _pos = (_pos + d.delta.dx / w).clamp(0.0, 1.0);
            });
          },
          child: Container(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 후 (전체)
                Image.file(widget.after, fit: BoxFit.contain),
                // 전 (왼쪽 _pos 만큼만 보이게 클립)
                ClipRect(
                  clipper: _LeftClipper(_pos),
                  child: Image.file(widget.before, fit: BoxFit.contain),
                ),
                // 라벨
                const Positioned(
                  left: 10,
                  top: 10,
                  child: _Tag(text: '전'),
                ),
                const Positioned(
                  right: 10,
                  top: 10,
                  child: _Tag(text: '후'),
                ),
                // 구분선 + 핸들
                Positioned(
                  left: _pos * w - 1,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 2, color: Colors.white),
                ),
                Positioned(
                  left: _pos * w - 18,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.unfold_more,
                          size: 20,
                          color: Colors.black87), // 좌우 드래그 핸들
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  final double fraction;
  const _LeftClipper(this.fraction);

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftClipper oldClipper) =>
      oldClipper.fraction != fraction;
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// 하단 선택 바
// ══════════════════════════════════════════════════════════════════════

class _SelectorBar extends StatelessWidget {
  final List<SiteRecord> photos;
  final SiteRecord? left;
  final SiteRecord? right;
  final void Function(_Side side) onPick;

  const _SelectorBar({
    required this.photos,
    required this.left,
    required this.right,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.md),
        child: Row(
          children: [
            Expanded(
              child: _SelectorTile(
                label: '전',
                record: left,
                onTap: () => onPick(_Side.left),
              ),
            ),
            const SizedBox(width: GeckoDimensions.sm),
            Expanded(
              child: _SelectorTile(
                label: '후',
                record: right,
                onTap: () => onPick(_Side.right),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectorTile extends StatelessWidget {
  final String label;
  final SiteRecord? record;
  final VoidCallback onTap;

  const _SelectorTile({
    required this.label,
    required this.record,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
      child: Container(
        padding: const EdgeInsets.all(GeckoDimensions.sm),
        decoration: BoxDecoration(
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
              child: record != null && record!.filePath != null
                  ? Image.file(File(record!.filePath!),
                      width: 40, height: 40, fit: BoxFit.cover)
                  : Container(
                      width: 40,
                      height: 40,
                      color: cs.surfaceContainerHighest,
                      child: const Icon(Icons.image_outlined, size: 20),
                    ),
            ),
            const SizedBox(width: GeckoDimensions.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$label 사진',
                      style: Theme.of(context).textTheme.labelMedium),
                  Text(
                    record?.phase.label ?? '선택',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.expand_more, size: 20),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// 사진 선택 시트
// ══════════════════════════════════════════════════════════════════════

class _PhotoPickerSheet extends StatelessWidget {
  final List<SiteRecord> photos;
  const _PhotoPickerSheet({required this.photos});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.md),
        child: GridView.builder(
          shrinkWrap: true,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: GeckoDimensions.xs,
            mainAxisSpacing: GeckoDimensions.xs,
          ),
          itemCount: photos.length,
          itemBuilder: (context, i) {
            final r = photos[i];
            return GestureDetector(
              onTap: () => Navigator.pop(context, r),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(File(r.filePath!), fit: BoxFit.cover),
                    Positioned(
                      left: 4,
                      top: 4,
                      child: _Tag(text: r.phase.label),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _NeedMorePhotos extends StatelessWidget {
  const _NeedMorePhotos();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.compare_outlined,
                size: 56, color: cs.primary.withValues(alpha: 0.5)),
            const SizedBox(height: GeckoDimensions.md),
            const Text('비교하려면 사진이 2장 이상 필요합니다',
                textAlign: TextAlign.center),
            const SizedBox(height: GeckoDimensions.xs),
            Text(
              '현장 상세에서 시공 전·후 사진을 먼저 기록하세요.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurface.withValues(alpha: 0.6),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
