import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/router/app_routes.dart';
import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/auth/domain/entities/auth_user.dart';

/// Authentication screen supporting email/password sign in and registration.
///
/// Displays an honest configuration banner when Supabase credentials are not
/// provided at build/run time instead of mocking authentication.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _displayNameController = TextEditingController();

  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final FormState? form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }

    await ref.read(authControllerProvider.notifier).submit(
          email: _emailController.text,
          password: _passwordController.text,
          displayName: _displayNameController.text,
        );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final AuthSessionState sessionState = ref.watch(authSessionStateProvider);
    final AuthControllerState formState = ref.watch(authControllerProvider);
    final bool isCloudConfigured = sessionState.isConfigured;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Account'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: AppSpacing.pagePadding,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BrandHeader(theme: theme, colors: colors),
                const SizedBox(height: AppSpacing.lg),
                if (!isCloudConfigured) ...[
                  _UnconfiguredCloudBanner(
                    onContinueLocal: () => context.go(AppRoutes.home),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (sessionState.isAuthenticated)
                  _SignedInCard(
                    user: sessionState.user!,
                    isSubmitting: formState.isSubmitting,
                    errorMessage: formState.errorMessage,
                    onSignOut: () =>
                        ref.read(authControllerProvider.notifier).signOut(),
                    onContinue: () => context.go(AppRoutes.home),
                  )
                else
                  Card(
                    child: Padding(
                      padding: AppSpacing.cardPadding,
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SegmentedButton<AuthFormMode>(
                              segments: const [
                                ButtonSegment<AuthFormMode>(
                                  value: AuthFormMode.signIn,
                                  label: Text('Sign In'),
                                  icon: Icon(Icons.login),
                                ),
                                ButtonSegment<AuthFormMode>(
                                  value: AuthFormMode.signUp,
                                  label: Text('Create Account'),
                                  icon: Icon(Icons.person_add_outlined),
                                ),
                              ],
                              selected: <AuthFormMode>{formState.mode},
                              onSelectionChanged: (Set<AuthFormMode> selection) {
                                ref
                                    .read(authControllerProvider.notifier)
                                    .setMode(selection.first);
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            if (formState.mode == AuthFormMode.signUp) ...[
                              TextFormField(
                                controller: _displayNameController,
                                enabled:
                                    isCloudConfigured && !formState.isSubmitting,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Display name (optional)',
                                  prefixIcon: Icon(Icons.badge_outlined),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                            TextFormField(
                              controller: _emailController,
                              enabled:
                                  isCloudConfigured && !formState.isSubmitting,
                              keyboardType: TextInputType.emailAddress,
                              autocorrect: false,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Email address',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (String? value) {
                                final String trimmed = value?.trim() ?? '';
                                if (trimmed.isEmpty) {
                                  return 'Enter your email address.';
                                }
                                if (!trimmed.contains('@') ||
                                    !trimmed.contains('.')) {
                                  return 'Enter a valid email address.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextFormField(
                              controller: _passwordController,
                              enabled:
                                  isCloudConfigured && !formState.isSubmitting,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) {
                                if (isCloudConfigured &&
                                    !formState.isSubmitting) {
                                  _handleSubmit();
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassword
                                      ? 'Show password'
                                      : 'Hide password',
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (String? value) {
                                final String raw = value ?? '';
                                if (raw.isEmpty) {
                                  return 'Enter your password.';
                                }
                                if (formState.mode == AuthFormMode.signUp &&
                                    raw.length < 6) {
                                  return 'Password must be at least 6 characters.';
                                }
                                return null;
                              },
                            ),
                            if (formState.errorMessage != null) ...[
                              const SizedBox(height: AppSpacing.sm),
                              _StatusMessageBox(
                                icon: Icons.error_outline,
                                message: formState.errorMessage!,
                                backgroundColor: colors.errorContainer,
                                foregroundColor: colors.onErrorContainer,
                              ),
                            ],
                            if (formState.infoMessage != null) ...[
                              const SizedBox(height: AppSpacing.sm),
                              _StatusMessageBox(
                                icon: Icons.mark_email_read_outlined,
                                message: formState.infoMessage!,
                                backgroundColor: colors.primaryContainer,
                                foregroundColor: colors.onPrimaryContainer,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            FilledButton(
                              onPressed:
                                  isCloudConfigured && !formState.isSubmitting
                                      ? _handleSubmit
                                      : null,
                              child: formState.isSubmitting
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      formState.mode == AuthFormMode.signIn
                                          ? 'Sign In'
                                          : 'Create Account',
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({
    required this.theme,
    required this.colors,
  });

  final ThemeData theme;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: colors.primaryContainer,
          child: Icon(
            Icons.inventory_2_outlined,
            size: 28,
            color: colors.onPrimaryContainer,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'SAVEBOX Vault',
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          'Sign in to sync your saved posts, collections, and AI metadata across devices.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _UnconfiguredCloudBanner extends StatelessWidget {
  const _UnconfiguredCloudBanner({
    required this.onContinueLocal,
  });

  final VoidCallback onContinueLocal;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      color: colors.surfaceContainer,
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Cloud sync is not configured',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Supabase credentials were not provided for this build. Pass --dart-define=SAVEBOX_SUPABASE_URL and --dart-define=SAVEBOX_SUPABASE_ANON_KEY to enable cloud sign-in.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: onContinueLocal,
                child: const Text('Continue in local mode'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignedInCard extends StatelessWidget {
  const _SignedInCard({
    required this.user,
    required this.isSubmitting,
    required this.onSignOut,
    required this.onContinue,
    this.errorMessage,
  });

  final AuthUser user;
  final bool isSubmitting;
  final VoidCallback onSignOut;
  final VoidCallback onContinue;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: colors.primaryContainer,
                child: Icon(
                  Icons.verified_user_outlined,
                  color: colors.onPrimaryContainer,
                ),
              ),
              title: Text(user.displayName ?? 'Signed in'),
              subtitle: Text(user.email),
            ),
            if (errorMessage != null) ...[
              const SizedBox(height: AppSpacing.xs),
              _StatusMessageBox(
                icon: Icons.error_outline,
                message: errorMessage!,
                backgroundColor: colors.errorContainer,
                foregroundColor: colors.onErrorContainer,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: onContinue,
              child: const Text('Open SAVEBOX'),
            ),
            const SizedBox(height: AppSpacing.xs),
            OutlinedButton(
              onPressed: isSubmitting ? null : onSignOut,
              child: const Text('Sign Out'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusMessageBox extends StatelessWidget {
  const _StatusMessageBox({
    required this.icon,
    required this.message,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String message;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: AppRadius.card,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: foregroundColor),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: foregroundColor,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
