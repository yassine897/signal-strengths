import 'package:flutter/material.dart';

class SignalBars extends StatelessWidget {
  const SignalBars({
    required this.bars,
    required this.color,
    this.barWidth = 9,
    this.maxHeight = 38,
    super.key,
  });

  final int bars;
  final Color color;
  final double barWidth;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final heights = [
      maxHeight * .28,
      maxHeight * .43,
      maxHeight * .60,
      maxHeight * .78,
      maxHeight,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(5, (index) {
        final active = index < bars;
        return Padding(
          padding: EdgeInsets.only(left: index == 0 ? 0 : barWidth * .42),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: barWidth,
            height: heights[index],
            decoration: BoxDecoration(
              color: active ? color : color.withValues(alpha: .22),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        );
      }),
    );
  }
}
