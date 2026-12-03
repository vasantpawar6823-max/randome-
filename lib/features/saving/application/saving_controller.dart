import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/collections/application/collections_controller.dart';
import 'package:savebox/features/dashboard/application/dashboard_controller.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/saving/data/repositories/fastapi_saving_repository.dart';
import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';
import 'package:savebox/features/saving/domain/repositories/saving_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Exposes the configured FastAPI backend URL, overridable in tests.
final apiBaseUrlProvider = Provider<String>((Ref ref) => AppConfig.apiBaseUrl);

/// Provides the active [SavingRepository] wired to Supabase auth and FastAPI.
final savingRepositoryProvider = Provider<SavingRepository>((Ref ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String baseUrl = ref.watch(apiBaseUrlProvider);
  final FastApiSavingRepository repository = FastApiSavingRepository(
    supabaseClient: client,
    apiBaseUrl: baseUrl,
  );
  ref.onDispose(repository.dispose);
  return repository;
});

/// UI submission state managed by [SavingController].
@immutable
class SavingState {
  const SavingState({
    this.isSubmitting = false,
    this.lastResult,
    this.errorMessage,
  });

  final bool isSubmitting;
  final SaveIngestResult? lastResult;
  final String? errorMessage;

  SavingState copyWith({
    bool? isSubmitting,
    SaveIngestResult? lastResult,
    String? errorMessage,
    bool clearResult = false,
    bool clearError = false,
  }) {
    return SavingState(
      isSubmitting: isSubmitting ?? this.isSubmitting,
      lastResult: clearResult ? null : (lastResult ?? this.lastResult),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SavingState &&
          runtimeType == other.runtimeType &&
          isSubmitting == other.isSubmitting &&
          lastResult == other.lastResult &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode => Object.hash(isSubmitting, lastResult, errorMessage);
}

/// Manages URL save ingestion and refreshes library/dashboard views on success.
class SavingController extends Notifier<SavingState> {
  @override
  SavingState build() => const SavingState();

  /// Clears previous submission results and errors.
  void reset() {
    state = const SavingState();
  }

  /// Submits [sharedText] to [SavingRepository.ingestUrl] and invalidates caches.
  ///
  /// Returns the [SaveIngestResult] on success, or `null` when an error occurs
  /// (populating [SavingState.errorMessage]).
  Future<SaveIngestResult?> ingestUrl({
    required String sharedText,
    String? collectionId,
    String? userNotes,
  }) async {
    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      clearResult: true,
    );

    try {
      final SaveIngestResult result = await ref
          .read(savingRepositoryProvider)
          .ingestUrl(
            sharedText: sharedText,
            collectionId: collectionId,
            userNotes: userNotes,
          );
      if (!ref.mounted) return result;

      state = SavingState(isSubmitting: false, lastResult: result);
      ref.invalidate(libraryControllerProvider);
      ref.invalidate(dashboardControllerProvider);
      if (collectionId != null && collectionId.trim().isNotEmpty) {
        ref.invalidate(collectionItemsProvider(collectionId.trim()));
        ref.invalidate(collectionsControllerProvider);
      }
      return result;
    } on SavingConfigurationException catch (error) {
      if (!ref.mounted) return null;
      state = SavingState(isSubmitting: false, errorMessage: error.message);
      return null;
    } on SavingFailureException catch (error) {
      if (!ref.mounted) return null;
      state = SavingState(isSubmitting: false, errorMessage: error.message);
      return null;
    } on FormatException catch (error) {
      if (!ref.mounted) return null;
      state = SavingState(isSubmitting: false, errorMessage: error.message);
      return null;
    } catch (_) {
      if (!ref.mounted) return null;
      state = const SavingState(
        isSubmitting: false,
        errorMessage: 'Unable to save link right now. Please try again.',
      );
      return null;
    }
  }
}

/// Exposes [SavingController] to Quick Save UI and share intent flows.
final savingControllerProvider =
    NotifierProvider<SavingController, SavingState>(SavingController.new);
