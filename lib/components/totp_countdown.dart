import 'package:flutter/material.dart';

/// A circular countdown indicator showing seconds remaining in a TOTP period.
///
/// The circle fills counter-clockwise. When [secondsRemaining] drops to 5 or
/// below the indicator turns red to signal an imminent code refresh.
class TotpCountdown extends StatelessWidget {
  /// Seconds remaining in the current TOTP period.
  final int secondsRemaining;

  /// Total period length in seconds (e.g. 30).
  final int period;

  /// Diameter of the countdown circle.
  final double size;

  const TotpCountdown({
    super.key,
    required this.secondsRemaining,
    required this.period,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final progress = secondsRemaining / period;
    final isUrgent = secondsRemaining <= 5;
    final color = isUrgent ? Colors.red : Theme.of(context).colorScheme.primary;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: progress,
            strokeWidth: 3,
            backgroundColor: color.withAlpha(40),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
          Text(
            '$secondsRemaining',
            style: TextStyle(
              fontSize: size * 0.35,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
