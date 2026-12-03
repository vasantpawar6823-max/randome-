import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/theme/app_spacing.dart';

/// Compact pill badge identifying a saved item's source [SocialPlatform].
class PlatformBadge extends StatelessWidget {
  const PlatformBadge({
    required this.platform,
    this.compact = false,
    super.key,
  });

  final SocialPlatform platform;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color badgeColor = platform.adaptiveAccentColor(theme.brightness);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? AppSpacing.xs : AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.12),
        borderRadius: AppRadius.chip,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            platform.icon,
            size: compact ? 13 : 15,
            color: badgeColor,
          ),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            platform.label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: badgeColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
