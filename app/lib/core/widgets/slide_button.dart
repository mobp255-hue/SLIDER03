import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

enum SlideButtonVariant { primary, secondary, ghost, danger }

/// Brand button with a built-in loading state. Disabled while busy so a double
/// tap cannot create two bookings or two payments.
class SlideButton extends StatelessWidget {
  const SlideButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.variant = SlideButtonVariant.primary,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final SlideButtonVariant variant;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final child = loading
        ? SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: variant == SlideButtonVariant.primary
                  ? AppColors.black
                  : AppColors.lime,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

    final handler = loading ? null : onPressed;

    final button = switch (variant) {
      SlideButtonVariant.primary => FilledButton(
          onPressed: handler,
          child: child,
        ),
      SlideButtonVariant.secondary => OutlinedButton(
          onPressed: handler,
          child: child,
        ),
      SlideButtonVariant.ghost => TextButton(
          onPressed: handler,
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          child: child,
        ),
      SlideButtonVariant.danger => FilledButton(
          onPressed: handler,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.danger,
            foregroundColor: AppColors.black,
          ),
          child: child,
        ),
    };

    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}
