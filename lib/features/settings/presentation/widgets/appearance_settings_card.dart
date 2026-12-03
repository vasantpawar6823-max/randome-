import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:savebox/features/settings/application/settings_providers.dart';

/// Card allowing the user to select and persist the active [ThemeMode].
class AppearanceSettingsCard extends ConsumerWidget {
  const AppearanceSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode currentMode = ref.watch(themeModeProvider);
    final bool isPersisted = ref.watch(isThemePersistedProvider);
    final ThemeData theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Theme mode', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.system,
                    label: Text('System'),
                    icon: Icon(Icons.brightness_auto_outlined),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.light,
                    label: Text('Light'),
                    icon: Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.dark,
                    label: Text('Dark'),
                    icon: Icon(Icons.dark_mode_outlined),
                  ),
                ],
                selected: <ThemeMode>{currentMode},
                onSelectionChanged: (Set<ThemeMode> selection) {
                  ref
                      .read(themeModeProvider.notifier)
                      .setThemeMode(selection.first);
                },
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              isPersisted
                  ? 'Preference is saved on this device.'
                  : 'Applies for this session (local storage unavailable).',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
