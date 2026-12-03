import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/platform_badge.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/collections/application/collections_controller.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/saving/application/saving_controller.dart';
import 'package:savebox/features/saving/domain/entities/save_ingest_result.dart';
import 'package:savebox/features/saving/domain/services/url_detector.dart';

/// Material 3 modal bottom sheet for saving a URL or shared text into SAVEBOX.
class QuickSaveSheet extends ConsumerStatefulWidget {
  const QuickSaveSheet({
    this.initialSharedText,
    super.key,
  });

  final String? initialSharedText;

  /// Opens [QuickSaveSheet] inside a scrollable modal bottom sheet.
  static Future<SaveIngestResult?> show(
    BuildContext context, {
    String? initialSharedText,
  }) {
    return showModalBottomSheet<SaveIngestResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        return QuickSaveSheet(initialSharedText: initialSharedText);
      },
    );
  }

  @override
  ConsumerState<QuickSaveSheet> createState() => _QuickSaveSheetState();
}

class _QuickSaveSheetState extends ConsumerState<QuickSaveSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  late final TextEditingController _notesController;

  String? _selectedCollectionId;
  CanonicalUrlResult? _detectedUrl;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.initialSharedText ?? '');
    _notesController = TextEditingController();
    _detectedUrl = UrlDetector.tryCanonicalize(_urlController.text);
    _urlController.addListener(_onUrlTextChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(savingControllerProvider.notifier).reset();
      }
    });
  }

  @override
  void dispose() {
    _urlController.removeListener(_onUrlTextChanged);
    _urlController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _onUrlTextChanged() {
    final CanonicalUrlResult? next =
        UrlDetector.tryCanonicalize(_urlController.text);
    if (next != _detectedUrl) {
      setState(() {
        _detectedUrl = next;
      });
    } else {
      // Rebuild to keep clear-button visibility synced when text changes.
      setState(() {});
    }
  }

  Future<void> _handleSave() async {
    final FormState? form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }

    final SaveIngestResult? result =
        await ref.read(savingControllerProvider.notifier).ingestUrl(
              sharedText: _urlController.text,
              collectionId: _selectedCollectionId,
              userNotes: _notesController.text,
            );

    if (!mounted || result == null) {
      return;
    }

    if (!result.isDuplicate) {
      final ScaffoldMessengerState? messenger =
          ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(result);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('Saved "${result.item.title}" to your vault.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final SavingState savingState = ref.watch(savingControllerProvider);
    final String apiBaseUrl = ref.watch(apiBaseUrlProvider).trim();
    final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
    final AuthSessionState authSession = ref.watch(authSessionStateProvider);
    final List<UserCollection> collections =
        ref.watch(collectionsControllerProvider).asData?.value ??
            const <UserCollection>[];

    final bool hasMatchingCollection = _selectedCollectionId != null &&
        collections.any((UserCollection c) => c.id == _selectedCollectionId);
    final String? effectiveCollectionId =
        hasMatchingCollection ? _selectedCollectionId : null;

    final SaveIngestResult? duplicateResult =
        (savingState.lastResult?.isDuplicate ?? false)
            ? savingState.lastResult
            : null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.add_link,
                    color: colors.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Quick Save',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Paste any social post, reel, video, or article link to extract metadata and save it to your vault.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (apiBaseUrl.isEmpty) ...[
                _StatusBanner(
                  icon: Icons.cloud_off_outlined,
                  title: 'Backend saving engine not configured',
                  message:
                      'Pass --dart-define=SAVEBOX_API_BASE_URL=... to connect the FastAPI saving service.',
                  backgroundColor: colors.surfaceContainerHighest,
                  foregroundColor: colors.onSurface,
                ),
                const SizedBox(height: AppSpacing.md),
              ] else if (isCloudConfigured && !authSession.isAuthenticated) ...[
                _StatusBanner(
                  icon: Icons.lock_outline,
                  title: 'Sign in required',
                  message:
                      'Sign in with your SAVEBOX account to save links to your cloud vault.',
                  backgroundColor: colors.secondaryContainer,
                  foregroundColor: colors.onSecondaryContainer,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextFormField(
                controller: _urlController,
                enabled: !savingState.isSubmitting,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'URL or shared text',
                  hintText: 'https://www.youtube.com/watch?v=...',
                  prefixIcon: const Icon(Icons.link),
                  suffixIcon: _urlController.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear URL',
                          onPressed: savingState.isSubmitting
                              ? null
                              : () => _urlController.clear(),
                          icon: const Icon(Icons.clear),
                        )
                      : null,
                ),
                validator: (String? value) {
                  final String raw = value?.trim() ?? '';
                  if (raw.isEmpty) {
                    return 'Paste or enter a link to save.';
                  }
                  if (UrlDetector.tryExtractFirstUrl(raw) == null) {
                    return 'No valid HTTP or HTTPS URL found.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              _DetectedUrlPreview(detected: _detectedUrl),
              const SizedBox(height: AppSpacing.md),
              if (collections.isNotEmpty) ...[
                DropdownButtonFormField<String?>(
                  initialValue: effectiveCollectionId,
                  decoration: const InputDecoration(
                    labelText: 'Collection (optional)',
                    prefixIcon: Icon(Icons.folder_outlined),
                  ),
                  items: <DropdownMenuItem<String?>>[
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('None'),
                    ),
                    for (final UserCollection collection in collections)
                      DropdownMenuItem<String?>(
                        value: collection.id,
                        child: Text(
                          collection.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: savingState.isSubmitting
                      ? null
                      : (String? value) {
                          setState(() {
                            _selectedCollectionId = value;
                          });
                        },
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextFormField(
                controller: _notesController,
                enabled: !savingState.isSubmitting,
                minLines: 2,
                maxLines: 4,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'Why did you save this?',
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.sticky_note_2_outlined),
                ),
              ),
              if (savingState.errorMessage != null) ...[
                const SizedBox(height: AppSpacing.md),
                _StatusBanner(
                  icon: Icons.error_outline,
                  title: 'Could not save link',
                  message: savingState.errorMessage!,
                  backgroundColor: colors.errorContainer,
                  foregroundColor: colors.onErrorContainer,
                ),
              ],
              if (duplicateResult != null) ...[
                const SizedBox(height: AppSpacing.md),
                _DuplicateSaveCard(result: duplicateResult),
              ],
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  TextButton(
                    onPressed: savingState.isSubmitting
                        ? null
                        : () => Navigator.of(context).pop(duplicateResult),
                    child: Text(duplicateResult != null ? 'Done' : 'Cancel'),
                  ),
                  FilledButton.icon(
                    onPressed: savingState.isSubmitting ? null : _handleSave,
                    icon: savingState.isSubmitting
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.onPrimary,
                            ),
                          )
                        : const Icon(Icons.bookmark_add_outlined),
                    label: Text(
                      savingState.isSubmitting
                          ? 'Saving...'
                          : (duplicateResult != null
                              ? 'Save Another'
                              : 'Save to Vault'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetectedUrlPreview extends StatelessWidget {
  const _DetectedUrlPreview({required this.detected});

  final CanonicalUrlResult? detected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    if (detected == null) {
      return Text(
        'Supported: Instagram, YouTube, Facebook, Threads, Pinterest, X, and web links.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: AppRadius.chip,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          PlatformBadge(platform: detected!.platform, compact: true),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              detected!.canonicalUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DuplicateSaveCard extends StatelessWidget {
  const _DuplicateSaveCard({required this.result});

  final SaveIngestResult result;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: colors.onSecondaryContainer,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Already saved in your vault',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onSecondaryContainer,
                  ),
                ),
              ),
              PlatformBadge(platform: result.item.platform, compact: true),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            result.item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSecondaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Existing item and any manual edits were preserved without creating a duplicate.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSecondaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.icon,
    required this.title,
    required this.message,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: AppRadius.card,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: foregroundColor),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foregroundColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foregroundColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
