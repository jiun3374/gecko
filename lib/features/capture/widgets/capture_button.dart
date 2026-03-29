import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../models/capture_mode.dart';

class CaptureButton extends StatefulWidget {
  final bool enabled;
  final VoidCallback? onPressed;
  final CaptureMode mode;
  final bool isRecording;

  const CaptureButton({
    super.key,
    this.enabled = true,
    this.onPressed,
    this.mode = CaptureMode.photo,
    this.isRecording = false,
  });

  @override
  State<CaptureButton> createState() => _CaptureButtonState();
}

class _CaptureButtonState extends State<CaptureButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
    );
    _scaleAnim = Tween<double>(begin: 1.0, end: 0.85).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (!widget.enabled && !widget.isRecording) return;
    if (widget.onPressed == null) return;
    HapticFeedback.mediumImpact();
    _animController.forward().then((_) => _animController.reverse());
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _handleTap,
      child: AnimatedBuilder(
        animation: _scaleAnim,
        builder: (context, child) => Transform.scale(
          scale: _scaleAnim.value,
          child: child,
        ),
        child: Opacity(
          opacity: (widget.enabled || widget.isRecording) ? 1.0 : 0.4,
          child: widget.mode == CaptureMode.photo
              ? _buildPhotoButton()
              : _buildVideoButton(),
        ),
      ),
    );
  }

  Widget _buildPhotoButton() {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
      ),
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildVideoButton() {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
      ),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: widget.isRecording ? 24 : 52,
          height: widget.isRecording ? 24 : 52,
          decoration: BoxDecoration(
            color: Colors.red,
            borderRadius: BorderRadius.circular(
              widget.isRecording ? 4 : 26,
            ),
          ),
        ),
      ),
    );
  }
}
