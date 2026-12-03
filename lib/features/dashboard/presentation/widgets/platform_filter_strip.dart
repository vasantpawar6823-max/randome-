import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/theme/app_spacing.dart';

/// Horizontally scrollable filter chips for all supported [SocialPlatform]s.
class PlatformFilterStrip extends StatelessWidget {
  const PlatformFilterStrip({
    required this.selectedPlatform,
    required this.onSelected,
    super.key,
  });

  final SocialPlatform? selectedPlatform;
  final ValueChanged<SocialPlatform?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: ChoiceChip(
              label: const Text('All'),
              selected: selectedPlatform == null,
              onSelected: (_) => onSelected(null),
            ),
          ),
          for (final SocialPlatform platform in SocialPlatform.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xs),
              child: ChoiceChip(
                avatar: Icon(
                  platform.icon,
                  size: 16,
                  color: selectedPlatform == platform
                      ? Theme.of(context).colorScheme.primary
                      : platform.adaptiveAccentColor(
                          Theme.of(context).brightness,
                        ),
                ),
                label: Text(platform.label),
                selected: selectedPlatform == platform,
                onSelected: (bool isSelected) {
                  onSelected(isSelected ? platform : null);
                },
              ),
            ),
        ],
      ),
    );
  }
}
