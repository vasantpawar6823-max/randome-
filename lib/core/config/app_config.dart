/// Runtime configuration loaded from compile-time `--dart-define` flags.
///
/// Secret API keys (such as Gemini or OpenAI keys) must never be placed in
/// client configuration; they belong exclusively in the Python FastAPI backend.
class AppConfig {
  const AppConfig._();

  /// Supabase project URL supplied via `--dart-define=SAVEBOX_SUPABASE_URL=...`.
  static const String supabaseUrl = String.fromEnvironment(
    'SAVEBOX_SUPABASE_URL',
  );

  /// Public Supabase anonymous key supplied via `--dart-define=SAVEBOX_SUPABASE_ANON_KEY=...`.
  static const String supabaseAnonKey = String.fromEnvironment(
    'SAVEBOX_SUPABASE_ANON_KEY',
  );

  /// Backend FastAPI base URL supplied via `--dart-define=SAVEBOX_API_BASE_URL=...`.
  static const String apiBaseUrl = String.fromEnvironment(
    'SAVEBOX_API_BASE_URL',
  );

  /// Returns `true` when cloud credentials are configured at build/run time.
  static bool get isCloudConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
