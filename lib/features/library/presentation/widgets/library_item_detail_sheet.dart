import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/platform_badge.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
import 'package:savebox/features/library/domain/repositories/ai_enrichment_repository.dart';
import 'package:url_launcher/url_launcher.dart';

/// Signature for launching external item URLs, injectable in tests.
typedef LibraryUrlLauncher = Future<bool> Function(Uri uri);

Future<bool> _defaultLaunchUrl(Uri uri) {
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Modal detail and metadata editor sheet for a [SavedItem].
class LibraryItemDetailSheet extends ConsumerStatefulWidget {
  const LibraryItemDetailSheet({
    required this.item,
    this.onLaunchUrl,
    super.key,
  });

  final SavedItem item;
  final LibraryUrlLauncher? onLaunchUrl;

  /// Opens [LibraryItemDetailSheet] inside a scrollable modal bottom sheet.
  static Future<void> show(
    BuildContext context, {
    required SavedItem item,
    LibraryUrlLauncher? onLaunchUrl,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        return LibraryItemDetailSheet(
          item: item,
          onLaunchUrl: onLaunchUrl,
        );
      },
    );
  }

  @override
  ConsumerState<LibraryItemDetailSheet> createState() =>
      _LibraryItemDetailSheetState();
}

class _LibraryItemDetailSheetState
    extends ConsumerState<LibraryItemDetailSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _categoryController;
  late final TextEditingController _hashtagsController;
  late final TextEditingController _notesController;

  late SavedItem _activeItem;
  late bool _isFavorite;
  late bool _isArchived;
  bool _isSaving = false;
  bool _isEnriching = false;
  String? _errorMessage;
  String? _aiStatusMessage;

  bool get _isBusy => _isSaving || _isEnriching;

  @override
  void initState() {
    super.initState();
    _activeItem = widget.item;
    _titleController = TextEditingController(text: _activeItem.title);
    _descriptionController =
        TextEditingController(text: _activeItem.description ?? '');
    _categoryController =
        TextEditingController(text: _activeItem.category ?? '');
    _hashtagsController = TextEditingController(
      text: _activeItem.hashtags.join(', '),
    );
    _notesController = TextEditingController(text: _activeItem.userNotes ?? '');
    _isFavorite = _activeItem.isFavorite;
    _isArchived = _activeItem.isArchived;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _categoryController.dispose();
    _hashtagsController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _openSourceUrl() async {
    final Uri? uri = Uri.tryParse(_activeItem.sourceUrl.trim());
    if (uri == null || !uri.hasScheme) {
      setState(() {
        _errorMessage = 'This item does not have a valid URL to open.';
      });
      return;
    }

    try {
      final LibraryUrlLauncher launcher =
          widget.onLaunchUrl ?? _defaultLaunchUrl;
      final bool launched = await launcher(uri);
      if (!launched && mounted) {
        setState(() {
          _errorMessage = 'Could not open ${_activeItem.sourceUrl}.';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not open link: $error';
      });
    }
  }

  SavedItemPatch _buildPatch() {
    final SavedItem original = _activeItem;
    final String nextTitle = _titleController.text.trim();
    final String nextDescription = _descriptionController.text.trim();
    final String nextCategory = _categoryController.text.trim();
    final String nextNotes = _notesController.text.trim();
    final List<String> nextHashtags = _parseHashtagsInput(
      _hashtagsController.text,
    );

    final String? origDescription = original.description?.trim();
    final String? origCategory = original.category?.trim();
    final String? origNotes = original.userNotes?.trim();

    final bool titleChanged = nextTitle != original.title.trim();
    final bool descriptionChanged = nextDescription != (origDescription ?? '');
    final bool categoryChanged = nextCategory != (origCategory ?? '');
    final bool notesChanged = nextNotes != (origNotes ?? '');
    final bool hashtagsChanged = !listEquals(nextHashtags, original.hashtags);
    final bool favoriteChanged = _isFavorite != original.isFavorite;
    final bool archivedChanged = _isArchived != original.isArchived;

    return SavedItemPatch(
      title: titleChanged ? nextTitle : null,
      description: descriptionChanged && nextDescription.isNotEmpty
          ? nextDescription
          : null,
      clearDescription: descriptionChanged && nextDescription.isEmpty,
      category:
          categoryChanged && nextCategory.isNotEmpty ? nextCategory : null,
      clearCategory: categoryChanged && nextCategory.isEmpty,
      hashtags: hashtagsChanged ? nextHashtags : null,
      userNotes: notesChanged && nextNotes.isNotEmpty ? nextNotes : null,
      clearUserNotes: notesChanged && nextNotes.isEmpty,
      isFavorite: favoriteChanged ? _isFavorite : null,
      isArchived: archivedChanged ? _isArchived : null,
    );
  }

  List<String> _parseHashtagsInput(String raw) {
    return raw
        .split(RegExp(r'[,\s]+'))
        .map((String tag) => tag.trim().replaceFirst(RegExp(r'^#+'), ''))
        .where((String tag) => tag.isNotEmpty)
        .toSet()
        .toList();
  }

  Future<void> _saveChanges() async {
    final FormState? form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }

    final SavedItemPatch patch = _buildPatch();
    if (patch.isEmpty) {
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await ref
          .read(libraryControllerProvider.notifier)
          .updateItem(_activeItem.id, patch);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.toString();
      });
    }
  }

  Future<void> _enrichWithAi() async {
    setState(() {
      _isEnriching = true;
      _errorMessage = null;
      _aiStatusMessage = null;
    });

    try {
      final AiEnrichmentOutcome outcome = await ref
          .read(libraryControllerProvider.notifier)
          .enrichItem(_activeItem.id);
      if (!mounted) return;

      final SavedItem updated = outcome.item;
      setState(() {
        _activeItem = updated;
        if (!updated.editedFields.contains('category')) {
          _categoryController.text = updated.category ?? '';
        }
        if (!updated.editedFields.contains('hashtags')) {
          _hashtagsController.text = updated.hashtags.join(', ');
        }
        _isEnriching = false;
        _aiStatusMessage = outcome.preservedUserFields.isEmpty
            ? 'AI category, summary, and tags updated.'
            : 'AI updated (preserved edits: ${outcome.preservedUserFields.join(', ')}).';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isEnriching = false;
        _errorMessage = error.toString();
      });
    }
  }

  Future<void> _confirmAndDelete() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Delete saved item?'),
          content: Text(
            'This permanently removes "${widget.item.title.isNotEmpty ? widget.item.title : widget.item.sourceUrl}" from your cloud library.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await ref
          .read(libraryControllerProvider.notifier)
          .deleteItem(widget.item.id);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final EdgeInsets viewInsets = MediaQuery.viewInsetsOf(context);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.lg + viewInsets.bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                PlatformBadge(platform: _activeItem.platform),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _enrichWithAi,
                      icon: _isEnriching
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: Text(_isEnriching ? 'Enriching...' : 'Enrich with AI'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _openSourceUrl,
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('Open Link'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              _activeItem.sourceUrl,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (_activeItem.authorName != null ||
                _activeItem.authorHandle != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                <String>[
                  if (_activeItem.authorName != null &&
                      _activeItem.authorName!.isNotEmpty)
                    _activeItem.authorName!,
                  if (_activeItem.authorHandle != null &&
                      _activeItem.authorHandle!.isNotEmpty)
                    _activeItem.authorHandle!,
                ].join(' '),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            if (_activeItem.aiSummary != null &&
                _activeItem.aiSummary!.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: AppRadius.card,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI Summary',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      _activeItem.aiSummary!.trim(),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
            if (_activeItem.editedFields.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xxs,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Protected user edits:',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  for (final String field in _activeItem.editedFields)
                    Chip(
                      label: Text(field),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            if (_aiStatusMessage != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: AppRadius.card,
                ),
                child: Text(
                  _aiStatusMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _titleController,
              enabled: !_isBusy,
              decoration: const InputDecoration(
                labelText: 'Title',
              ),
              validator: (String? value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Title cannot be empty.';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _descriptionController,
              enabled: !_isBusy,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                labelText: 'Description',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _categoryController,
              enabled: !_isBusy,
              decoration: InputDecoration(
                labelText: 'Category',
                hintText: _activeItem.aiCategory != null
                    ? 'AI suggested: ${_activeItem.aiCategory}'
                    : 'e.g. Engineering, Design, Recipes',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _hashtagsController,
              enabled: !_isBusy,
              decoration: const InputDecoration(
                labelText: 'Hashtags',
                hintText: 'Comma or space separated (e.g. flutter, riverpod)',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _notesController,
              enabled: !_isBusy,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                labelText: 'Personal Notes',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Favorite'),
              secondary: Icon(
                _isFavorite ? Icons.favorite : Icons.favorite_border,
                color: _isFavorite ? colors.error : null,
              ),
              value: _isFavorite,
              onChanged: _isBusy
                  ? null
                  : (bool value) => setState(() => _isFavorite = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Archived'),
              secondary: const Icon(Icons.archive_outlined),
              value: _isArchived,
              onChanged: _isBusy
                  ? null
                  : (bool value) => setState(() => _isArchived = value),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: AppRadius.card,
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isBusy ? null : _confirmAndDelete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text(
                      'Delete',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _isBusy ? null : _saveChanges,
                    child: _isSaving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(
                            'Save Changes',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
