import 'package:flutter/material.dart';

/// Nhấp nháy nền đỏ (dùng cho món đã hết hàng).
class BlinkRed extends StatefulWidget {
  const BlinkRed({
    super.key,
    required this.child,
    this.enabled = true,
    this.borderRadius = 12,
    this.from = const Color(0xFFFFEBEE),
    this.to = const Color(0xFFEF5350),
  });
  final Color from;
  final Color to;
  final Widget child;
  final bool enabled;
  final double borderRadius;

  @override
  State<BlinkRed> createState() => _BlinkRedState();
}

class _BlinkRedState extends State<BlinkRed>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(BlinkRed old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    // Trong kiểm thử tự động không cho nhấp nháy mãi (pumpAndSettle sẽ chờ vô hạn).
    final testing = WidgetsBinding.instance.runtimeType.toString().contains(
      'Test',
    );
    if (widget.enabled && !testing) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
      _c.value = widget.enabled ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: Color.lerp(widget.from, widget.to, _c.value),
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
        child: child,
      ),
      child: widget.child,
    );
  }
}
