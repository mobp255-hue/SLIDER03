import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../utils/money.dart';

class MoneyText extends StatelessWidget {
  const MoneyText(
    this.amount, {
    super.key,
    required this.currency,
    this.style,
    this.color,
  });

  final num amount;
  final String currency;
  final TextStyle? style;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      Money.format(amount, currency),
      style: (style ?? Theme.of(context).textTheme.headlineMedium)
          ?.copyWith(color: color ?? AppColors.white),
    );
  }
}

class PriceTag extends StatelessWidget {
  const PriceTag({
    super.key,
    required this.amount,
    required this.currency,
    this.caption,
    this.selected = false,
  });

  final num amount;
  final String currency;
  final String? caption;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          Money.format(amount, currency),
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: selected ? AppColors.black : AppColors.lime,
          ),
        ),
        if (caption != null)
          Text(
            caption!,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              color: selected
                  ? AppColors.black.withValues(alpha: 0.7)
                  : AppColors.textMuted,
            ),
          ),
      ],
    );
  }
}
