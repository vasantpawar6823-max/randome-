import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savebox/features/library/data/repositories/fastapi_ai_enrichment_repository.dart';
import 'package:savebox/features/library/domain/repositories/ai_enrichment_repository.dart';

void main() {
  group('FastApiAiEnrichmentRepository', () {
    test('throws honest configuration exception when apiBaseUrl is missing', () async {
      final FastApiAiEnrichmentRepository repo = FastApiAiEnrichmentRepository(
        supabaseClient: null,
        apiBaseUrl: '',
      );

      await expectLater(
        repo.enrichItem('item-1'),
        throwsA(isA<AiEnrichmentConfigurationException>()),
      );
    });

    test('posts to /api/v1/ai/enrich/{id} and parses preserved fields', () async {
      late Uri capturedUri;
      final MockClient mockClient = MockClient((http.Request request) async {
        capturedUri = request.url;
        expect(request.method, 'POST');
        expect(request.headers['Authorization'], 'Bearer jwt-token');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'preserved_user_fields': <String>['category'],
            'item': <String, dynamic>{
              'id': 'item-1',
              'user_id': 'user-1',
              'source_url': 'https://example.com/post',
              'platform': 'website',
              'title': 'Clean Code',
              'category': 'User Custom',
              'ai_category': 'Engineering',
              'ai_summary': 'Summary text.',
              'hashtags': <String>['cleancode', 'dart'],
              'edited_fields': <String, dynamic>{'category': true},
              'saved_at': '2026-12-03T10:00:00Z',
            },
          }),
          200,
        );
      });

      final FastApiAiEnrichmentRepository repo = FastApiAiEnrichmentRepository(
        supabaseClient: null,
        apiBaseUrl: 'https://api.savebox.test/',
        httpClient: mockClient,
        accessTokenProvider: () => 'jwt-token',
      );

      final AiEnrichmentOutcome outcome = await repo.enrichItem('item-1');
      expect(capturedUri.toString(), 'https://api.savebox.test/api/v1/ai/enrich/item-1');
      expect(outcome.preservedUserFields, <String>['category']);
      expect(outcome.item.category, 'User Custom');
      expect(outcome.item.aiCategory, 'Engineering');
      expect(outcome.item.aiSummary, 'Summary text.');
    });
  });
}
