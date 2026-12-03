import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';

/// Root widget configuring theming and declarative routing for SAVEBOX.
class SaveboxApp extends ConsumerWidget {
  const SaveboxApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GoRouter router = ref.watch(appRouterProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'SAVEBOX',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
