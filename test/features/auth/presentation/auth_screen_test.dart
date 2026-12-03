import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_theme.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/data/repositories/supabase_auth_repository.dart';
import 'package:savebox/features/auth/domain/entities/auth_sign_up_result.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';
import 'package:savebox/features/auth/domain/repositories/auth_repository.dart';
import 'package:savebox/features/auth/presentation/screens/auth_screen.dart';

class _WidgetFakeAuthRepository implements AuthRepository {
  _WidgetFakeAuthRepository({this.failSignIn = false});

  final bool failSignIn;
  final StreamController<AuthUser?> _controller =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _user;

  @override
  bool get isConfigured => true;

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> authStateChanges() => _controller.stream;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (failSignIn) {
      throw const AuthFailureException('Invalid email or password');
    }
    final AuthUser user = AuthUser(id: 'u-1', email: email.trim());
    _user = user;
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
      id: 'u-2',
      email: email.trim(),
      displayName: displayName,
    );
    _user = user;
    _controller.add(user);
    return AuthSignUpResult(user: user);
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  testWidgets('shows honest unconfigured-cloud banner when cloud is not configured', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const AuthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cloud sync is not configured'), findsOneWidget);
    expect(find.text('Continue in local mode'), findsOneWidget);

    final FilledButton submitButton =
        tester.widget<FilledButton>(find.byType(FilledButton));
    expect(submitButton.onPressed, isNull);
  });

  testWidgets('supports Sign In / Create Account toggle and displays auth errors', (
    WidgetTester tester,
  ) async {
    final _WidgetFakeAuthRepository fakeRepo =
        _WidgetFakeAuthRepository(failSignIn: true);
    addTearDown(fakeRepo.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const AuthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cloud sync is not configured'), findsNothing);

    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('Display name (optional)'), findsOneWidget);

    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Display name (optional)'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'alex@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'secret123',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid email or password'), findsOneWidget);
  });
}
