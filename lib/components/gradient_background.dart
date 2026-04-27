import 'package:flutter/material.dart';

import '../config/app_colors.dart';

/// Standard top-to-bottom NAVY_DARK -> DEEP_DARK background used by most screens.
class GradientBackground extends StatelessWidget {
  final Widget child;
  final List<double> stops;
  final List<Color> colors;

  const GradientBackground({
    super.key,
    required this.child,
    this.stops = const [0.0, 0.3],
    this.colors = const [AppColors.NAVY_DARK, AppColors.DEEP_DARK],
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: stops,
        ),
      ),
      child: child,
    );
  }
}
