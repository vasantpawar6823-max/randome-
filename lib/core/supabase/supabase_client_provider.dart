import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:savebox/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

bool _supabaseInitialized = false;

/// Tracks whether [Supabase.initialize] has completed in this process.
bool get isSupabaseInitialized => _supabaseInitialized;

/// Initializes Supabase only when runtime `--dart-define` credentials exist.
///
/// Returns `true` when initialization succeeds, or `false` when cloud
/// credentials are not configured. Never falls back to hardcoded keys.
Future<bool> initializeSupabaseIfConfigured() async {
  if (!AppConfig.isCloudConfigured) {
    return false;
  }
  if (_supabaseInitialized) {
    return true;
  }

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
  );
  _supabaseInitialized = true;
  return true;
}

/// Exposes whether cloud configuration is active, overridable in tests.
final cloudConfiguredProvider = Provider<bool>(
  (Ref ref) => AppConfig.isCloudConfigured,
);

/// Provides the initialized [SupabaseClient], or `null` when cloud is unconfigured.
///
/// Callers must handle a `null` client gracefully instead of assuming cloud
/// connectivity or falling back to fake data.
final supabaseClientProvider = Provider<SupabaseClient?>((Ref ref) {
  final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
  if (!isCloudConfigured || !_supabaseInitialized) {
    return null;
  }
  return Supabase.instance.client;
});
