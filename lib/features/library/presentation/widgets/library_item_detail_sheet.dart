import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/platform_badge.dart';
import 'package:savebox/features/library/application/library_controller.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:savebox/features/library/domain/entities/saved_item_patch.dart';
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

  late bool _isFavorite;
  late bool _isArchived;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.item.title);
    _descriptionController =
        TextEditingController(text: widget.item.description ?? '');
    _categoryController =
        TextEditingController(text: widget.item.category ?? '');
    _hashtagsController = TextEditingController(
      text: widget.item.hashtags.join(', '),
    );
    _notesController = TextEditingController(text: widget.item.userNotes ?? '');
    _isFavorite = widget.item.isFavorite;
    _isArchived = widget.item.isArchived;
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
    final Uri? uri = Uri.tryParse(widget.item.sourceUrl.trim());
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
          _errorMessage = 'Could not open ${widget.item.sourceUrl}.';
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
    final SavedItem original = widget.item;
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
          .updateItem(widget.item.id, patch);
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
                PlatformBadge(platform: widget.item.platform),
                OutlinedButton.icon(
                  onPressed: _isSaving ? null : _openSourceUrl,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Open Link'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              widget.item.sourceUrl,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (widget.item.authorName != null ||
                widget.item.authorHandle != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                <String>[
                  if (widget.item.authorName != null &&
                      widget.item.authorName!.isNotEmpty)
                    widget.item.authorName!,
                  if (widget.item.authorHandle != null &&
                      widget.item.authorHandle!.isNotEmpty)
                    widget.item.authorHandle!,
                ].join(' '),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            if (widget.item.aiSummary != null &&
                widget.item.aiSummary!.trim().isNotEmpty) ...[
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
                      widget.item.aiSummary!.trim(),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
            if (widget.item.editedFields.isNotEmpty) ...[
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
                  for (final String field in widget.item.editedFields)
                    Chip(
                      label: Text(field),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _titleController,
              enabled: !_isSaving,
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
              enabled: !_isSaving,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                labelText: 'Description',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _categoryController,
              enabled: !_isSaving,
              decoration: InputDecoration(
                labelText: 'Category',
                hintText: widget.item.aiCategory != null
                    ? 'AI suggested: ${widget.item.aiCategory}'
                    : 'e.g. Engineering, Design, Recipes',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _hashtagsController,
              enabled: !_isSaving,
              decoration: const InputDecoration(
                labelText: 'Hashtags',
                hintText: 'Comma or space separated (e.g. flutter, riverpod)',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _notesController,
              enabled: !_isSaving,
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
              onChanged: _isSaving
                  ? null
                  : (bool value) => setState(() => _isFavorite = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Archived'),
              secondary: const Icon(Icons.archive_outlined),
              value: _isArchived,
              onChanged: _isSaving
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
                    onPressed: _isSaving ? null : _confirmAndDelete,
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
                    onPressed: _isSaving ? null : _saveChanges,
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
