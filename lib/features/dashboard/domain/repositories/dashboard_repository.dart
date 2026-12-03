import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/dashboard/domain/entities/dashboard_overview.dart';

/// Contract for loading Home Dashboard data from local or remote storage.
abstract interface class DashboardRepository {
  /// Loads dashboard metrics, recent saved items, and collection summaries.
  Future<DashboardOverview> fetchOverview({SocialPlatform? platformFilter});
}
