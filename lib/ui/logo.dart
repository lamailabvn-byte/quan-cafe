import 'package:flutter/material.dart';

/// Logo Coffee Yến Lan (hình tròn, nền trong suốt).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 96});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 16)],
    ),
    child: Image.asset(
      'assets/logo.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
    ),
  );
}
