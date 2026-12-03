import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/dashboard/data/repositories/empty_dashboard_repository.dart';
import 'package:savebox/features/dashboard/data/repositories/supabase_dashboard_repository.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Provides the active [DashboardRepository] implementation.
///
/// Uses [SupabaseDashboardRepository] when cloud credentials are configured and
/// the user is signed in, falling back cleanly to [EmptyDashboardRepository].
final dashboardRepositoryProvider = Provider<DashboardRepository>((Ref ref) {
  final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final AuthSessionState authSession = ref.watch(authSessionStateProvider);

  if (!isCloudConfigured || client == null || !authSession.isAuthenticated) {
    return EmptyDashboardRepository(isCloudConfigured: isCloudConfigured);
  }
  return SupabaseDashboardRepository(
    client,
    isCloudConfigured: isCloudConfigured,
  );
});

/// Manages the asynchronous state and platform filtering of the Home Dashboard.
class DashboardController extends AsyncNotifier<DashboardOverview> {
  SocialPlatform? _activeFilter;

  @override
  Future<DashboardOverview> build() {
    final DashboardRepository repository =
        ref.watch(dashboardRepositoryProvider);
    return repository.fetchOverview(platformFilter: _activeFilter);
  }

  /// Applies or clears a [SocialPlatform] filter and reloads overview data.
  Future<void> selectPlatform(SocialPlatform? platform) async {
    _activeFilter = platform;
    await refresh();
  }

  /// Reloads dashboard overview data while preserving the active filter.
  Future<void> refresh() async {
    state = const AsyncLoading<DashboardOverview>();
    final AsyncValue<DashboardOverview> next =
        await AsyncValue.guard(_fetchOverview);
    if (!ref.mounted) return;
    state = next;
  }

  Future<DashboardOverview> _fetchOverview() {
    return ref
        .read(dashboardRepositoryProvider)
        .fetchOverview(platformFilter: _activeFilter);
  }
}

/// Exposes [DashboardController] to the Home Dashboard presentation layer.
final dashboardControllerProvider =
    AsyncNotifierProvider<DashboardController, DashboardOverview>(
  DashboardController.new,
  retry: (int retryCount, Object error) => null,
);
