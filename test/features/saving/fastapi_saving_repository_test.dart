import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savebox/core/constants/social_platform.dart';
import 'package:savebox/features/saving/data/repositories/fastapi_saving_repository.dart';
import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';

void main() {
  group('FastApiSavingRepository configuration checks', () {
    test('throws SavingConfigurationException when apiBaseUrl is empty', () async {
      final FastApiSavingRepository repository = FastApiSavingRepository(
        supabaseClient: null,
        apiBaseUrl: '',
        accessTokenProvider: () => 'jwt-token',
      );

      expect(repository.isConfigured, isFalse);
      await expectLater(
        repository.ingestUrl(sharedText: 'https://dart.dev'),
        throwsA(isA<SavingConfigurationException>()),
      );
    });

    test('throws SavingConfigurationException when SupabaseClient is unconfigured', () async {
      final FastApiSavingRepository repository = FastApiSavingRepository(
        supabaseClient: null,
        apiBaseUrl: 'https://api.savebox.test',
      );

      expect(repository.isConfigured, isFalse);
      await expectLater(
        repository.ingestUrl(sharedText: 'https://dart.dev'),
        throwsA(isA<SavingConfigurationException>()),
      );
    });

    test('throws SavingConfigurationException when user accessToken is missing', () async {
      final FastApiSavingRepository repository = FastApiSavingRepository(
        supabaseClient: null,
        apiBaseUrl: 'https://api.savebox.test',
        accessTokenProvider: () => null,
      );

      await expectLater(
        repository.ingestUrl(sharedText: 'https://dart.dev'),
        throwsA(isA<SavingConfigurationException>()),
      );
    });
  });

  group('FastApiSavingRepository HTTP ingestion', () {
    test('sends Bearer JWT and JSON payload to /api/v1/saves/ingest and parses response', () async {
      Uri? capturedUri;
      Map<String, String>? capturedHeaders;
      Map<String, dynamic>? capturedBody;

      final MockClient mockClient = MockClient((http.Request request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;

        return http.Response(
          jsonEncode(<String, dynamic>{
            'item': <String, dynamic>{
              'id': 'item-123',
              'user_id': 'user-456',
              'source_url': 'https://youtu.be/dQw4w9WgXcQ?si=track',
              'canonical_url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
              'canonical_url_hash': 'hash-yt',
              'platform': 'youtube',
              'title': 'Flutter Clean Architecture',
              'description': 'Layer boundaries explained',
              'author_name': 'Flutter Dev',
              'author_handle': '@flutterdev',
              'hashtags': <String>['flutter', 'architecture'],
              'user_notes': 'Watch at 5:20',
              'edited_fields': <String, dynamic>{'title': true},
              'is_favorite': false,
              'is_archived': false,
              'saved_at': '2026-12-03T10:00:00.000Z',
            },
            'is_duplicate': false,
            'extraction_status': 'complete',
          }),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final FastApiSavingRepository repository = FastApiSavingRepository(
        supabaseClient: null,
        apiBaseUrl: 'https://api.savebox.test/',
        httpClient: mockClient,
        accessTokenProvider: () => 'supabase-jwt-123',
      );

      final SaveIngestResult result = await repository.ingestUrl(
        sharedText: 'Watch https://youtu.be/dQw4w9WgXcQ?si=track',
        collectionId: 'col-99',
        userNotes: 'Watch at 5:20',
      );

      expect(
        capturedUri.toString(),
        'https://api.savebox.test/api/v1/saves/ingest',
      );
      expect(capturedHeaders?['Authorization'], 'Bearer supabase-jwt-123');
      expect(capturedBody, <String, dynamic>{
        'shared_text': 'Watch https://youtu.be/dQw4w9WgXcQ?si=track',
        'collection_id': 'col-99',
        'user_notes': 'Watch at 5:20',
      });

      expect(result.isDuplicate, isFalse);
      expect(result.extractionStatus, 'complete');
      expect(result.item.id, 'item-123');
      expect(result.item.platform, SocialPlatform.youtube);
      expect(result.item.title, 'Flutter Clean Architecture');
      expect(result.item.editedFields, <String>{'title'});
    });

    test('parses duplicate response accurately', () async {
      final MockClient mockClient = MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'item': <String, dynamic>{
              'id': 'item-dup',
              'user_id': 'user-456',
              'source_url': 'https://x.com/user/status/999',
              'platform': 'x',
              'title': 'Existing Edited Title',
              'edited_fields': <String, dynamic>{'title': true},
              'saved_at': '2026-12-01T10:00:00.000Z',
            },
            'is_duplicate': true,
            'extraction_status': 'duplicate',
          }),
          200,
        );
      });

      final FastApiSavingRepository repository = FastApiSavingRepository(
        supabaseClient: null,
        apiBaseUrl: 'https://api.savebox.test',
        httpClient: mockClient,
        accessTokenProvider: () => 'supabase-jwt-123',
      );

      final SaveIngestResult result = await repository.ingestUrl(
        sharedText: 'https://twitter.com/user/status/999?s=20',
      );

      expect(result.isDuplicate, isTrue);
      expect(result.extractionStatus, 'duplicate');
      expect(result.item.title, 'Existing Edited Title');
    });

    test('throws SavingFailureException with FastAPI detail on HTTP error', () async {
      final MockClient mockClient = MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'detail': 'Private or loopback URLs are not allowed.',
          }),
          422,
        );
      });

      final FastApiSavingRepository repository = FastApiSavingRepository(
        supabaseClient: null,
        apiBaseUrl: 'https://api.savebox.test',
        httpClient: mockClient,
        accessTokenProvider: () => 'supabase-jwt-123',
      );

      await expectLater(
        repository.ingestUrl(sharedText: 'http://127.0.0.1:8080/internal'),
        throwsA(
          isA<SavingFailureException>()
              .having((SavingFailureException e) => e.statusCode, 'statusCode', 422)
              .having(
                (SavingFailureException e) => e.message,
                'message',
                'Private or loopback URLs are not allowed.',
              ),
        ),
      );
    });
  });
}
