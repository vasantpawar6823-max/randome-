import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/auth/data/repositories/supabase_auth_repository.dart';

void main() {
  group('SupabaseAuthRepository when cloud is unconfigured', () {
    test('reports unconfigured and fails honestly without mock fallback', () async {
      const SupabaseAuthRepository repository = SupabaseAuthRepository(null);

      expect(repository.isConfigured, isFalse);
      expect(repository.currentUser, isNull);
      expect(await repository.authStateChanges().toList(), isEmpty);

      await expectLater(
        repository.signInWithEmail(
          email: 'user@example.com',
          password: 'password123',
        ),
        throwsA(isA<AuthConfigurationException>()),
      );

      await expectLater(
        repository.signUpWithEmail(
          email: 'user@example.com',
          password: 'password123',
        ),
        throwsA(isA<AuthConfigurationException>()),
      );

      await expectLater(repository.signOut(), completes);
    });
  });

  group('Supabase providers when AppConfig.isCloudConfigured is false', () {
    test('supabaseClientProvider returns null safely', () async {
      expect(await initializeSupabaseIfConfigured(), isFalse);

      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(cloudConfiguredProvider), isFalse);
      expect(container.read(supabaseClientProvider), isNull);
    });
  });
}
