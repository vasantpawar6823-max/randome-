import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/core/theme/theme_mode_provider.dart';
import 'package:savebox/features/saving/application/share_intent_coordinator.dart';

/// Root widget configuring theming, declarative routing, and share-intent capture.
class SaveboxApp extends ConsumerWidget {
  const SaveboxApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GoRouter router = ref.watch(appRouterProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);
    final ShareIntentState shareState = ref.watch(shareIntentCoordinatorProvider);

    if (shareState.pendingSharedText != null && !shareState.isSheetOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final BuildContext? navContext =
            router.routerDelegate.navigatorKey.currentContext;
        if (navContext != null) {
          ref
              .read(shareIntentCoordinatorProvider.notifier)
              .openPendingSheetIfReady(navContext);
        }
      });
    }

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
