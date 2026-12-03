import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';

/// Contract for ingesting shared URLs into the SAVEBOX saving engine.
abstract class SavingRepository {
  /// Extracts metadata, deduplicates, and persists the first URL in [sharedText].
  Future<SaveIngestResult> ingestUrl({
    required String sharedText,
    String? collectionId,
    String? userNotes,
  });
}
