import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/section_header.dart';
import 'package:savebox/features/settings/presentation/widgets/account_status_card.dart';
import 'package:savebox/features/settings/presentation/widgets/appearance_settings_card.dart';
import 'package:savebox/features/settings/presentation/widgets/environment_status_card.dart';

/// Settings screen exposing appearance controls, account status, and
/// environment/storage readiness.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    this.accountSlot,
    super.key,
  });

  /// Optional custom widget replacing the default [AccountStatusCard] slot.
  final Widget? accountSlot;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: AppSpacing.pagePadding,
        children: [
          const SectionHeader(title: 'Appearance'),
          const SizedBox(height: AppSpacing.xs),
          const AppearanceSettingsCard(),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'Account'),
          const SizedBox(height: AppSpacing.xs),
          accountSlot ?? const AccountStatusCard(),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'Environment'),
          const SizedBox(height: AppSpacing.xs),
          const EnvironmentStatusCard(),
        ],
      ),
    );
  }
}
