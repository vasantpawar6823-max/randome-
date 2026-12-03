import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/widgets/sync_status_pill.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';
import 'package:savebox/features/dashboard/domain/repositories/dashboard_repository.dart';

/// Repository returning an honest empty dashboard state when Supabase is
/// unconfigured or the user is not signed in.
class EmptyDashboardRepository implements DashboardRepository {
  const EmptyDashboardRepository({this.isCloudConfigured});

  final bool? isCloudConfigured;

  @override
  Future<DashboardOverview> fetchOverview({
    SocialPlatform? platformFilter,
  }) async {
    final bool configured = isCloudConfigured ?? AppConfig.isCloudConfigured;
    return DashboardOverview.empty(
      syncState: configured
          ? SyncConnectionState.localOnly
          : SyncConnectionState.notConfigured,
      selectedPlatformFilter: platformFilter,
    );
  }
}
