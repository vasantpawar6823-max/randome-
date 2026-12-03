import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:savebox/core/config/app_config.dart';
import 'package:savebox/features/library/data/repositories/supabase_library_repository.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/repositories/ai_enrichment_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Thrown when AI enrichment is requested without backend or auth configuration.
class AiEnrichmentConfigurationException implements Exception {
  const AiEnrichmentConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when the FastAPI AI enrichment endpoint returns an error.
class AiEnrichmentFailureException implements Exception {
  const AiEnrichmentFailureException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Signature for reading the current user's Bearer access token.
typedef AiAccessTokenProvider = String? Function();

/// [AiEnrichmentRepository] backed by FastAPI `POST /api/v1/ai/enrich/{itemId}`.
class FastApiAiEnrichmentRepository implements AiEnrichmentRepository {
  FastApiAiEnrichmentRepository({
    required this.supabaseClient,
    String? apiBaseUrl,
    http.Client? httpClient,
    this.accessTokenProvider,
    this.requestTimeout = const Duration(seconds: 30),
  })  : _apiBaseUrl = (apiBaseUrl ?? AppConfig.apiBaseUrl).trim(),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  final SupabaseClient? supabaseClient;
  final String _apiBaseUrl;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final AiAccessTokenProvider? accessTokenProvider;
  final Duration requestTimeout;

  /// Closes the internally created HTTP client, if any.
  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  @override
  Future<AiEnrichmentOutcome> enrichItem(String itemId) async {
    final String baseUrl = _normalizeBaseUrl(_apiBaseUrl);
    if (baseUrl.isEmpty) {
      throw const AiEnrichmentConfigurationException(
        'Backend API URL is not configured. Pass --dart-define=SAVEBOX_API_BASE_URL to enable AI enrichment.',
      );
    }

    if (supabaseClient == null && accessTokenProvider == null) {
      throw const AiEnrichmentConfigurationException(
        'Cloud authentication is not configured. Supply SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY.',
      );
    }

    final String? accessToken = (accessTokenProvider ??
        () => supabaseClient?.auth.currentSession?.accessToken)();
    if (accessToken == null || accessToken.trim().isEmpty) {
      throw const AiEnrichmentConfigurationException(
        'Sign in with your SAVEBOX account to run AI enrichment.',
      );
    }

    final Uri endpoint = Uri.parse('$baseUrl/api/v1/ai/enrich/$itemId');
    final http.Response response;
    try {
      response = await _httpClient
          .post(
            endpoint,
            headers: <String, String>{
              'Accept': 'application/json',
              'Authorization': 'Bearer ${accessToken.trim()}',
            },
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const AiEnrichmentFailureException(
        'AI enrichment timed out while waiting for the backend.',
      );
    } on http.ClientException catch (error) {
      throw AiEnrichmentFailureException(
        'Could not reach SAVEBOX AI backend: ${error.message}',
      );
    } catch (error) {
      throw AiEnrichmentFailureException('AI enrichment failed: $error');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiEnrichmentFailureException(
        _extractErrorMessage(response),
        statusCode: response.statusCode,
      );
    }

    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object from AI endpoint.');
      }
      final Object? rawItem = decoded['item'];
      if (rawItem is! Map<String, dynamic>) {
        throw const FormatException('Missing item payload in AI response.');
      }
      final SavedItem updated = SupabaseLibraryRepository.mapRow(rawItem);
      final Object? rawPreserved = decoded['preserved_user_fields'];
      final List<String> preserved = rawPreserved is List<Object?>
          ? rawPreserved.whereType<String>().toList()
          : const <String>[];
      return AiEnrichmentOutcome(
        item: updated,
        preservedUserFields: preserved,
      );
    } on FormatException catch (error) {
      throw AiEnrichmentFailureException(
        'Invalid response from AI backend: ${error.message}',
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
      if (decoded is Map<String, dynamic> && decoded['detail'] is String) {
        final String detail = (decoded['detail'] as String).trim();
        if (detail.isNotEmpty) {
          return detail;
        }
      }
    } on FormatException {
      // Fall through to status code message.
    }
    return 'AI backend returned HTTP ${response.statusCode}.';
  }
}
