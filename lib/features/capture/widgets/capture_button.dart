import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class CaptureButton extends StatefulWidget {
  final bool enabled;
  final bool autoMode;
  final VoidCallback? onPressed;

  const CaptureButton({
    super.key,
    this.enabled = true,
    this.autoMode = false,
    this.onPressed,
  });

  @override
  State<CaptureButton> createState() => _CaptureButtonState();
}

class _CaptureButtonState extends State<CaptureButton>
    with TickerProviderStateMixin {
  late final AnimationController _tapController;
  late final Animation<double> _scaleAnim;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _tapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
    );
    _scaleAnim = Tween<double>(begin: 1.0, end: 0.85).animate(
      CurvedAnimation(parent: _tapController, curve: Curves.easeInOut),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _tapController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (widget.autoMode) return;
    if (!widget.enabled) return;
    if (widget.onPressed == null) return;
    HapticFeedback.mediumImpact();
    _tapController.forward().then((_) => _tapController.reverse());
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final inactiveOpacity = widget.autoMode ? 0.7 : 0.4;
    return GestureDetector(
      onTap: _handleTap,
      child: AnimatedBuilder(
        animation:
            widget.autoMode ? _pulseAnim : _scaleAnim,
        builder: (context, child) => Transform.scale(
          scale: widget.autoMode ? _pulseAnim.value : _scaleAnim.value,
          child: child,
        ),
        child: Opacity(
          opacity: widget.enabled ? 1.0 : inactiveOpacity,
          child: _buildButton(),
        ),
      ),
    );
  }

  Widget _buildButton() {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
      ),
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.autoMode
              ? Colors.white.withValues(alpha: 0.6)
              : Colors.white,
        ),
        child: widget.autoMode
            ? const Icon(Icons.auto_mode, color: Colors.black87, size: 28)
            : null,
      ),
    );
  }
}
