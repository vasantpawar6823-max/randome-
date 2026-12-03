import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/core/router/app_routes.dart';
import 'package:savebox/core/router/app_shell_scaffold.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/auth/presentation/screens/auth_screen.dart';
import 'package:savebox/features/collections/presentation/screens/collections_screen.dart';
import 'package:savebox/features/dashboard/presentation/screens/home_dashboard_screen.dart';
import 'package:savebox/features/library/presentation/screens/library_screen.dart';
import 'package:savebox/features/search/presentation/screens/search_screen.dart';
import 'package:savebox/features/settings/presentation/screens/settings_screen.dart';

/// Builds a fresh [GoRouter] configured with auth and stateful bottom-tab branches.
///
/// Auth redirects are enforced only when [isCloudConfigured] is `true`, keeping
/// all Phase 1 routes directly accessible when cloud credentials are absent.
GoRouter createAppRouter({
  String initialLocation = AppRoutes.home,
  bool? isCloudConfigured,
  bool Function()? isAuthenticated,
  Listenable? refreshListenable,
}) {
  final bool cloudConfigured =
      isCloudConfigured ?? AppConfig.isCloudConfigured;
  final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
    debugLabel: 'root',
  );

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    refreshListenable: refreshListenable,
    redirect: (BuildContext context, GoRouterState state) {
      if (!cloudConfigured) {
        return null;
      }

      final bool authed = isAuthenticated?.call() ?? false;
      final bool onAuthRoute = state.matchedLocation == AppRoutes.auth;

      if (!authed && !onAuthRoute) {
        return AppRoutes.auth;
      }
      if (authed && onAuthRoute) {
        return AppRoutes.home;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.auth,
        builder: (BuildContext context, GoRouterState state) =>
            const AuthScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (
          BuildContext context,
          GoRouterState state,
          StatefulNavigationShell navigationShell,
        ) {
          return AppShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (BuildContext context, GoRouterState state) =>
                    const HomeDashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.library,
                builder: (BuildContext context, GoRouterState state) =>
                    const LibraryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.search,
                builder: (BuildContext context, GoRouterState state) =>
                    const SearchScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.collections,
                builder: (BuildContext context, GoRouterState state) =>
                    const CollectionsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (BuildContext context, GoRouterState state) =>
                    const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// Provides the application's [GoRouter] instance via Riverpod.
final appRouterProvider = Provider<GoRouter>((Ref ref) {
  final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
  final ValueNotifier<int> authRefreshNotifier = ValueNotifier<int>(0);

  ref.listen<AuthSessionState>(
    authSessionStateProvider,
    (AuthSessionState? previous, AuthSessionState next) {
      authRefreshNotifier.value++;
    },
  );

  final GoRouter router = createAppRouter(
    isCloudConfigured: isCloudConfigured,
    isAuthenticated: () => ref.read(authSessionStateProvider).isAuthenticated,
    refreshListenable: authRefreshNotifier,
  );
  ref.onDispose(() {
    router.dispose();
    authRefreshNotifier.dispose();
  });
  return router;
});
