import 'package:material_ui/material_ui.dart';

import '../models/enums.dart';
import '../theme/app_colors.dart';

enum StatusTone { positive, live, warning, danger, neutral, info }

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    this.tone = StatusTone.neutral,
    this.icon,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;

  factory StatusPill.booking(BookingStatus status) {
    final tone = switch (status) {
      BookingStatus.completed => StatusTone.positive,
      BookingStatus.inProgress ||
      BookingStatus.driverArriving ||
      BookingStatus.assigned =>
        StatusTone.live,
      BookingStatus.searching || BookingStatus.requested => StatusTone.info,
      BookingStatus.noDrivers ||
      BookingStatus.expired ||
      BookingStatus.cancelled =>
        StatusTone.danger,
      BookingStatus.driverArrived => StatusTone.warning,
    };
    return StatusPill(label: status.label, tone: tone);
  }

  factory StatusPill.driver(DriverStatus status) => StatusPill(
        label: status.label,
        tone: switch (status) {
          DriverStatus.approved => StatusTone.positive,
          DriverStatus.pending => StatusTone.warning,
          DriverStatus.rejected || DriverStatus.suspended => StatusTone.danger,
        },
      );

  factory StatusPill.payment(PaymentStatus status) => StatusPill(
        label: status.label,
        tone: switch (status) {
          PaymentStatus.paid => StatusTone.positive,
          PaymentStatus.pending ||
          PaymentStatus.authorised =>
            StatusTone.warning,
          PaymentStatus.failed || PaymentStatus.cancelled => StatusTone.danger,
          PaymentStatus.refunded => StatusTone.info,
        },
      );

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      StatusTone.positive => AppColors.success,
      StatusTone.live => AppColors.lime,
      StatusTone.warning => AppColors.warning,
      StatusTone.danger => AppColors.danger,
      StatusTone.info => AppColors.info,
      StatusTone.neutral => AppColors.textSecondary,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
