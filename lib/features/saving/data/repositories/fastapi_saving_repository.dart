import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/features/library/data/repositories/supabase_library_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';
import 'package:savebox/features/saving/domain/repositories/saving_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Thrown when saving is attempted without a configured backend URL or active auth session.
class SavingConfigurationException implements Exception {
  const SavingConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when the FastAPI saving endpoint rejects or fails to process a request.
class SavingFailureException implements Exception {
  const SavingFailureException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Signature for reading the current user's Bearer access token.
typedef AccessTokenProvider = String? Function();

/// [SavingRepository] backed by the Python FastAPI `/api/v1/saves/ingest` endpoint.
///
/// Fails honestly with [SavingConfigurationException] whenever [apiBaseUrl] is
/// empty or Supabase authentication is unavailable, never fabricating saves.
class FastApiSavingRepository implements SavingRepository {
  FastApiSavingRepository({
    required this.supabaseClient,
    String? apiBaseUrl,
    http.Client? httpClient,
    this.accessTokenProvider,
    this.requestTimeout = const Duration(seconds: 20),
  })  : _apiBaseUrl = (apiBaseUrl ?? AppConfig.apiBaseUrl).trim(),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  final SupabaseClient? supabaseClient;
  final String _apiBaseUrl;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final AccessTokenProvider? accessTokenProvider;
  final Duration requestTimeout;

  /// Whether both a backend API base URL and an auth source are configured.
  bool get isConfigured =>
      _normalizeBaseUrl(_apiBaseUrl).isNotEmpty &&
      (supabaseClient != null || accessTokenProvider != null);

  /// Closes the internally created HTTP client, if any.
  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  @override
  Future<SaveIngestResult> ingestUrl({
    required String sharedText,
    String? collectionId,
    String? userNotes,
  }) async {
    final String baseUrl = _normalizeBaseUrl(_apiBaseUrl);
    if (baseUrl.isEmpty) {
      throw const SavingConfigurationException(
        'Backend API URL is not configured. Pass --dart-define=SAVEBOX_API_BASE_URL to enable saving.',
      );
    }

    if (supabaseClient == null && accessTokenProvider == null) {
      throw const SavingConfigurationException(
        'Cloud authentication is not configured. Supply SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY to save links.',
      );
    }

    final String? accessToken =
        (accessTokenProvider ?? () => supabaseClient?.auth.currentSession?.accessToken)();
    if (accessToken == null || accessToken.trim().isEmpty) {
      throw const SavingConfigurationException(
        'Sign in with your SAVEBOX account to save links to your vault.',
      );
    }

    final String trimmedText = sharedText.trim();
    if (trimmedText.isEmpty) {
      throw const SavingFailureException('Enter or paste a URL to save.');
    }

    final Uri endpoint = Uri.parse('$baseUrl/api/v1/saves/ingest');
    final Map<String, dynamic> payload = <String, dynamic>{
      'shared_text': trimmedText,
      if (collectionId != null && collectionId.trim().isNotEmpty)
        'collection_id': collectionId.trim(),
      if (userNotes != null && userNotes.trim().isNotEmpty)
        'user_notes': userNotes.trim(),
    };

    final http.Response response;
    try {
      response = await _httpClient
          .post(
            endpoint,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer ${accessToken.trim()}',
            },
            body: jsonEncode(payload),
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const SavingFailureException(
        'Saving timed out while contacting the SAVEBOX backend.',
      );
    } on http.ClientException catch (error) {
      throw SavingFailureException(
        'Could not reach SAVEBOX backend: ${error.message}',
      );
    } catch (error) {
      throw SavingFailureException('Failed to save link: $error');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SavingFailureException(
        _extractErrorMessage(response),
        statusCode: response.statusCode,
      );
    }

    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object from saving API.');
      }
      final Object? rawItem = decoded['item'];
      if (rawItem is! Map<String, dynamic>) {
        throw const FormatException('Missing saved item payload in response.');
      }
      final SavedItem item = SupabaseLibraryRepository.mapRow(rawItem);
      final bool isDuplicate = (decoded['is_duplicate'] as bool?) ?? false;
      final String extractionStatus =
          (decoded['extraction_status'] as String?) ?? 'complete';
      return SaveIngestResult(
        item: item,
        isDuplicate: isDuplicate,
        extractionStatus: extractionStatus,
      );
    } on FormatException catch (error) {
      throw SavingFailureException(
        'Invalid response from saving backend: ${error.message}',
      );
    }
  }

  static String _normalizeBaseUrl(String raw) {
    String trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static String _extractErrorMessage(http.Response response) {
    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final Object? detail = decoded['detail'];
        if (detail is String && detail.trim().isNotEmpty) {
          return detail.trim();
        }
        if (detail is List && detail.isNotEmpty) {
          final Object? first = detail.first;
          if (first is Map && first['msg'] is String) {
            return (first['msg'] as String).trim();
          }
        }
      }
    } catch (_) {
      // Fall back to HTTP status message below when body is not JSON.
    }
    return 'Saving failed with HTTP ${response.statusCode}.';
  }
}
