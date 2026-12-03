import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/core/storage/database_provider.dart';
import 'package:savebox/core/storage/savebox_database.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/sync/sync_engine.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/saving/application/saving_controller.dart';
import 'package:savebox/features/search/data/repositories/offline_first_search_repository.dart';
import 'package:savebox/features/search/data/repositories/supabase_search_repository.dart';
import 'package:savebox/features/search/domain/entities/search_mode.dart';
import 'package:savebox/features/search/domain/entities/search_query.dart';
import 'package:savebox/features/search/domain/entities/search_result.dart';
import 'package:savebox/features/search/domain/repositories/search_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Immutable UI and query state for [SearchController].
@immutable
class SearchState {
  const SearchState({
    this.queryText = '',
    this.mode = SearchMode.keyword,
    this.selectedPlatform,
    this.isLoading = false,
    this.hasSearched = false,
    this.results = const <SearchResult>[],
    this.errorMessage,
    this.semanticUnavailableReason,
  });

  final String queryText;
  final SearchMode mode;
  final SocialPlatform? selectedPlatform;
  final bool isLoading;
  final bool hasSearched;
  final List<SearchResult> results;
  final String? errorMessage;
  final String? semanticUnavailableReason;

  SearchState copyWith({
    String? queryText,
    SearchMode? mode,
    SocialPlatform? selectedPlatform,
    bool clearPlatform = false,
    bool? isLoading,
    bool? hasSearched,
    List<SearchResult>? results,
    String? errorMessage,
    bool clearError = false,
    String? semanticUnavailableReason,
    bool clearSemanticUnavailableReason = false,
  }) {
    return SearchState(
      queryText: queryText ?? this.queryText,
      mode: mode ?? this.mode,
      selectedPlatform: clearPlatform
          ? null
          : (selectedPlatform ?? this.selectedPlatform),
      isLoading: isLoading ?? this.isLoading,
      hasSearched: hasSearched ?? this.hasSearched,
      results: results ?? this.results,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      semanticUnavailableReason: clearSemanticUnavailableReason
          ? null
          : (semanticUnavailableReason ?? this.semanticUnavailableReason),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchState &&
          runtimeType == other.runtimeType &&
          queryText == other.queryText &&
          mode == other.mode &&
          selectedPlatform == other.selectedPlatform &&
          isLoading == other.isLoading &&
          hasSearched == other.hasSearched &&
          listEquals(results, other.results) &&
          errorMessage == other.errorMessage &&
          semanticUnavailableReason == other.semanticUnavailableReason;

  @override
  int get hashCode => Object.hash(
        queryText,
        mode,
        selectedPlatform,
        isLoading,
        hasSearched,
        Object.hashAll(results),
        errorMessage,
        semanticUnavailableReason,
      );
}

/// Provides the active [SearchRepository] backed by Supabase, FastAPI, and Drift cache.
final searchRepositoryProvider = Provider<SearchRepository>((Ref ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String apiBaseUrl = ref.watch(apiBaseUrlProvider);
  final SupabaseSearchRepository repository = SupabaseSearchRepository(
    client,
    apiBaseUrl: apiBaseUrl,
  );
  ref.onDispose(repository.dispose);

  final SaveboxDatabase? db = ref.watch(localDatabaseProvider);
  final String? userId = ref.watch(authSessionStateProvider).user?.id;
  if (db == null || userId == null) {
    return repository;
  }
  return OfflineFirstSearchRepository(
    remote: repository,
    database: db,
    userId: userId,
    onOfflineFallback: (String error) {
      unawaited(
        ref.read(syncControllerProvider.notifier).markOfflinePending(
              userId,
              error,
            ),
      );
    },
  );
});

/// Manages search query inputs, mode switching, platform filtering, and results.
class SearchController extends Notifier<SearchState> {
  @override
  SearchState build() => const SearchState();

  /// Updates the current query text without immediately hitting the backend.
  void updateQueryText(String text) {
    if (state.queryText == text) {
      return;
    }
    state = state.copyWith(queryText: text, clearError: true);
  }

  /// Switches between [SearchMode.keyword] and [SearchMode.semantic].
  Future<void> setMode(SearchMode mode) async {
    if (state.mode == mode) {
      return;
    }

    final SearchRepository repository = ref.read(searchRepositoryProvider);
    final bool semanticUnavailable =
        mode == SearchMode.semantic &&
        repository is SupabaseSearchRepository &&
        !repository.isSemanticConfigured;

    state = state.copyWith(
      mode: mode,
      clearError: true,
      semanticUnavailableReason: semanticUnavailable
          ? SupabaseSearchRepository.defaultSemanticUnavailableMessage
          : null,
      clearSemanticUnavailableReason: !semanticUnavailable,
      results: semanticUnavailable ? const <SearchResult>[] : state.results,
    );

    if (!semanticUnavailable &&
        (state.hasSearched ||
            state.queryText.trim().isNotEmpty ||
            state.selectedPlatform != null)) {
      await executeSearch();
    }
  }

  /// Selects or clears a [SocialPlatform] filter and refreshes active searches.
  Future<void> selectPlatform(SocialPlatform? platform) async {
    state = state.copyWith(
      selectedPlatform: platform,
      clearPlatform: platform == null,
      clearError: true,
    );

    if (state.mode == SearchMode.semantic &&
        state.semanticUnavailableReason != null) {
      return;
    }

    if (platform == null && state.queryText.trim().isEmpty) {
      state = state.copyWith(
        hasSearched: false,
        results: const <SearchResult>[],
      );
      return;
    }

    await executeSearch();
  }

  /// Executes a search using the current state (or [overrideText] if supplied).
  Future<void> executeSearch([String? overrideText]) async {
    final String effectiveText = overrideText ?? state.queryText;
    final SearchQuery query = SearchQuery(
      text: effectiveText.trim(),
      mode: state.mode,
      platform: state.selectedPlatform,
    );

    final SearchRepository repository = ref.read(searchRepositoryProvider);
    final bool isCloudConfigured = ref.read(cloudConfiguredProvider);

    if (query.mode == SearchMode.semantic &&
        repository is SupabaseSearchRepository &&
        !repository.isSemanticConfigured) {
      state = state.copyWith(
        queryText: effectiveText,
        isLoading: false,
        hasSearched: true,
        results: const <SearchResult>[],
        clearError: true,
        semanticUnavailableReason:
            SupabaseSearchRepository.defaultSemanticUnavailableMessage,
      );
      return;
    }

    if (!isCloudConfigured && query.mode == SearchMode.keyword) {
      state = state.copyWith(
        queryText: effectiveText,
        isLoading: false,
        hasSearched: false,
        results: const <SearchResult>[],
        clearError: true,
      );
      return;
    }

    if (query.isEmpty) {
      state = state.copyWith(
        queryText: effectiveText,
        isLoading: false,
        hasSearched: false,
        results: const <SearchResult>[],
        clearError: true,
        clearSemanticUnavailableReason: true,
      );
      return;
    }

    state = state.copyWith(
      queryText: effectiveText,
      isLoading: true,
      clearError: true,
      clearSemanticUnavailableReason: true,
    );

    try {
      final List<SearchResult> results = await repository.search(query);
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        hasSearched: true,
        results: results,
      );
    } on SemanticSearchUnavailableException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        hasSearched: true,
        results: const <SearchResult>[],
        semanticUnavailableReason: error.message,
      );
    } on SearchConfigurationException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        hasSearched: true,
        results: const <SearchResult>[],
        errorMessage: error.message,
      );
    } on SearchFailureException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        hasSearched: true,
        results: const <SearchResult>[],
        errorMessage: error.message,
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        hasSearched: true,
        results: const <SearchResult>[],
        errorMessage: 'Search failed unexpectedly. Please try again.',
      );
    }
  }

  /// Clears search text, platform filter, and displayed results.
  void clearSearch() {
    state = SearchState(
      mode: state.mode,
      semanticUnavailableReason: state.mode == SearchMode.semantic
          ? state.semanticUnavailableReason
          : null,
    );
  }
}

/// Exposes [SearchController] to the Search presentation layer.
final searchControllerProvider =
    NotifierProvider<SearchController, SearchState>(
  SearchController.new,
);
