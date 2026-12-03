import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/app.dart';
import 'package:savebox/core/router/app_router.dart';
import 'package:savebox/core/router/app_routes.dart';
import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_sign_up_result.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';
import 'package:savebox/features/auth/domain/repositories/auth_repository.dart';

class _RouterFakeAuthRepository implements AuthRepository {
  _RouterFakeAuthRepository({AuthUser? initialUser})
      : _currentUser = initialUser;

  final StreamController<AuthUser?> _controller =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _currentUser;

  @override
  bool get isConfigured => true;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> authStateChanges() => _controller.stream;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final AuthUser user = AuthUser(id: 'u-1', email: email.trim());
    _currentUser = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<AuthSignUpResult> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final AuthUser user = AuthUser(
      id: 'u-1',
      email: email.trim(),
      displayName: displayName,
    );
    _currentUser = user;
    _controller.add(user);
    return AuthSignUpResult(user: user);
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

Finder _navTab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );

void main() {
  testWidgets('SaveboxApp navigates across all five primary shell tabs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter();
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SAVEBOX'), findsOneWidget);

    await tester.tap(_navTab('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Cloud library not configured'), findsOneWidget);

    await tester.tap(_navTab('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Cloud search is not configured'), findsOneWidget);

    await tester.tap(_navTab('Collections'));
    await tester.pumpAndSettle();
    expect(find.text('Cloud collections not configured'), findsOneWidget);

    await tester.tap(_navTab('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
  });

  testWidgets('allows /auth directly without redirect when cloud is unconfigured', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(false),
          appRouterProvider.overrideWith((Ref ref) {
            final router = createAppRouter(
              initialLocation: AppRoutes.auth,
              isCloudConfigured: false,
            );
            ref.onDispose(router.dispose);
            return router;
          }),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cloud sync is not configured'), findsOneWidget);

    await tester.tap(find.text('Continue in local mode'));
    await tester.pumpAndSettle();
    expect(find.text('SAVEBOX'), findsOneWidget);
  });

  testWidgets('redirects to /auth when cloud is configured and navigates to /home after sign-in', (
    WidgetTester tester,
  ) async {
    final _RouterFakeAuthRepository fakeRepo = _RouterFakeAuthRepository();
    addTearDown(fakeRepo.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SAVEBOX Vault'), findsOneWidget);
    expect(find.text('Cloud sync is not configured'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'alex@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'password123',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('SAVEBOX'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('redirects authenticated user away from /auth to /home and back on sign-out', (
    WidgetTester tester,
  ) async {
    final _RouterFakeAuthRepository fakeRepo = _RouterFakeAuthRepository(
      initialUser: const AuthUser(id: 'u-1', email: 'alex@example.com'),
    );
    addTearDown(fakeRepo.dispose);

    final ProviderContainer container = ProviderContainer(
      overrides: [
        cloudConfiguredProvider.overrideWithValue(true),
        authRepositoryProvider.overrideWithValue(fakeRepo),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SaveboxApp(),
      ),
    );
    await tester.pumpAndSettle();

    container.read(appRouterProvider).go(AppRoutes.auth);
    await tester.pumpAndSettle();
    expect(find.text('SAVEBOX'), findsOneWidget);

    await container.read(authControllerProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(find.text('SAVEBOX Vault'), findsOneWidget);
  });
}
