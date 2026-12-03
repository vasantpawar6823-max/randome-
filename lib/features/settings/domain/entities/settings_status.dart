/// Account and authentication status summary displayed in Settings.
class SettingsAccountStatus {
  const SettingsAccountStatus({
    required this.isCloudConfigured,
    required this.isSignedIn,
    this.displayName,
    this.email,
    this.statusMessage,
  });

  /// Whether cloud authentication is configured via runtime defines.
  final bool isCloudConfigured;

  /// Whether an authenticated user session is currently active.
  final bool isSignedIn;

  /// Optional display name for the signed-in user.
  final String? displayName;

  /// Optional email address for the signed-in user.
  final String? email;

  /// Optional custom status summary overriding the default copy.
  final String? statusMessage;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SettingsAccountStatus &&
        other.isCloudConfigured == isCloudConfigured &&
        other.isSignedIn == isSignedIn &&
        other.displayName == displayName &&
        other.email == email &&
        other.statusMessage == statusMessage;
  }

  @override
  int get hashCode => Object.hash(
    isCloudConfigured,
    isSignedIn,
    displayName,
    email,
    statusMessage,
  );
}

/// Environment and storage readiness status displayed in Settings.
class SettingsEnvironmentStatus {
  const SettingsEnvironmentStatus({
    required this.isCloudConfigured,
    required this.isApiConfigured,
    required this.isOfflineStorageReady,
    required this.offlineStorageSummary,
  });

  /// Whether Supabase URL and anon key are configured via `--dart-define`.
  final bool isCloudConfigured;

  /// Whether the FastAPI backend URL is configured via `--dart-define`.
  final bool isApiConfigured;

  /// Whether Phase 5 offline Drift/SQLite storage is active.
  final bool isOfflineStorageReady;

  /// Honest status description for local/offline storage.
  final String offlineStorageSummary;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SettingsEnvironmentStatus &&
        other.isCloudConfigured == isCloudConfigured &&
        other.isApiConfigured == isApiConfigured &&
        other.isOfflineStorageReady == isOfflineStorageReady &&
        other.offlineStorageSummary == offlineStorageSummary;
  }

  @override
  int get hashCode => Object.hash(
    isCloudConfigured,
    isApiConfigured,
    isOfflineStorageReady,
    offlineStorageSummary,
  );
}
