import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/empty_state_card.dart';
import 'package:savebox/core/widgets/platform_badge.dart';
import 'package:savebox/features/collections/application/collections_controller.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/presentation/widgets/collection_form_dialog.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';
import 'package:url_launcher/url_launcher.dart';

/// Displays metadata and saved items belonging to a single [UserCollection].
class CollectionDetailScreen extends ConsumerWidget {
  const CollectionDetailScreen({
    required this.collectionId,
    this.initialCollection,
    super.key,
  });

  final String collectionId;
  final UserCollection? initialCollection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<UserCollection>> collectionsAsync =
        ref.watch(collectionsControllerProvider);
    final UserCollection? collection = _findCollection(
      collectionsAsync.asData?.value,
      collectionId,
    ) ??
        initialCollection;

    final AsyncValue<List<SavedItem>> itemsAsync =
        ref.watch(collectionItemsProvider(collectionId));

    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Color accentColor = resolveCollectionColor(
      collection?.colorHex,
      colors.primary,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(collection?.name ?? 'Collection'),
        actions: [
          if (collection != null)
            PopupMenuButton<_CollectionMenuAction>(
              tooltip: 'Collection actions',
              onSelected: (_CollectionMenuAction action) {
                switch (action) {
                  case _CollectionMenuAction.rename:
                    _handleRename(context, ref, collection);
                  case _CollectionMenuAction.delete:
                    _handleDelete(context, ref, collection);
                }
              },
              itemBuilder: (BuildContext context) => const [
                PopupMenuItem<_CollectionMenuAction>(
                  value: _CollectionMenuAction.rename,
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Rename / Edit'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem<_CollectionMenuAction>(
                  value: _CollectionMenuAction.delete,
                  child: ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text('Delete collection'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(collectionItemsProvider(collectionId));
          await ref.read(collectionsControllerProvider.notifier).refresh();
        },
        child: ListView(
          padding: AppSpacing.pagePadding,
          children: [
            if (collection != null) ...[
              Card(
                child: Padding(
                  padding: AppSpacing.cardPadding,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.14),
                          borderRadius: AppRadius.card,
                        ),
                        child: Icon(
                          resolveCollectionIcon(collection.iconName),
                          color: accentColor,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              collection.name,
                              style: theme.textTheme.titleLarge,
                            ),
                            if (collection.description != null &&
                                collection.description!.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.xxs),
                              Text(
                                collection.description!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              _itemCountLabel(
                                itemsAsync.asData?.value.length ??
                                    collection.itemCount,
                              ),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: accentColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            itemsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (Object error, StackTrace stackTrace) => EmptyStateCard(
                icon: Icons.error_outline,
                title: 'Could not load collection items',
                description: error.toString(),
                actionLabel: 'Retry',
                onAction: () =>
                    ref.invalidate(collectionItemsProvider(collectionId)),
              ),
              data: (List<SavedItem> items) {
                if (items.isEmpty) {
                  return const EmptyStateCard(
                    icon: Icons.bookmarks_outlined,
                    title: 'No items in this collection',
                    description:
                        'Assign saved posts or articles to this collection from your Library to see them here.',
                  );
                }
                return Column(
                  children: [
                    for (final SavedItem item in items) ...[
                      _CollectionItemCard(
                        item: item,
                        onOpenUrl: () => _openSourceUrl(context, item.sourceUrl),
                        onRemove: () =>
                            _handleRemoveItem(context, ref, item),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  UserCollection? _findCollection(
    List<UserCollection>? collections,
    String targetId,
  ) {
    if (collections == null) {
      return null;
    }
    for (final UserCollection collection in collections) {
      if (collection.id == targetId) {
        return collection;
      }
    }
    return null;
  }

  String _itemCountLabel(int count) =>
      count == 1 ? '1 saved item' : '$count saved items';

  Future<void> _handleRename(
    BuildContext context,
    WidgetRef ref,
    UserCollection collection,
  ) async {
    final CollectionFormValue? result = await showCollectionFormDialog(
      context: context,
      existing: collection,
    );
    if (result == null || !context.mounted) {
      return;
    }

    try {
      await ref.read(collectionsControllerProvider.notifier).updateCollection(
            id: collection.id,
            name: result.name,
            description: result.description,
            iconName: result.iconName,
            colorHex: result.colorHex,
          );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _handleDelete(
    BuildContext context,
    WidgetRef ref,
    UserCollection collection,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('Delete "${collection.name}"?'),
        content: const Text(
          'This removes the collection folder. Your saved items stay safe in your Library.',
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
      ),
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    try {
      await ref
          .read(collectionsControllerProvider.notifier)
          .deleteCollection(collection.id);
      if (!context.mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _handleRemoveItem(
    BuildContext context,
    WidgetRef ref,
    SavedItem item,
  ) async {
    try {
      await ref
          .read(collectionsControllerProvider.notifier)
          .removeItemFromCollection(
            collectionId: collectionId,
            itemId: item.id,
          );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _openSourceUrl(BuildContext context, String rawUrl) async {
    final Uri? uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid item URL.')),
      );
      return;
    }
    final bool launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open source link.')),
      );
    }
  }
}

enum _CollectionMenuAction { rename, delete }

class _CollectionItemCard extends StatelessWidget {
  const _CollectionItemCard({
    required this.item,
    required this.onOpenUrl,
    required this.onRemove,
  });

  final SavedItem item;
  final VoidCallback onOpenUrl;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String displayTitle =
        item.title.trim().isNotEmpty ? item.title : item.sourceUrl;

    return Card(
      child: InkWell(
        onTap: onOpenUrl,
        borderRadius: AppRadius.card,
        child: Padding(
          padding: AppSpacing.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PlatformBadge(platform: item.platform, compact: true),
                  const SizedBox(width: AppSpacing.xs),
                  if (item.category != null && item.category!.isNotEmpty)
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: AppSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: AppRadius.chip,
                        ),
                        child: Text(
                          item.category!,
                          style: theme.textTheme.labelMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Open source link',
                    onPressed: onOpenUrl,
                    icon: const Icon(Icons.open_in_new, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Remove from collection',
                    onPressed: onRemove,
                    icon: const Icon(Icons.playlist_remove_outlined, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                displayTitle,
                style: theme.textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                item.sourceUrl,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (item.hashtags.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: item.hashtags.take(4).map((String tag) {
                    final String label = tag.startsWith('#') ? tag : '#$tag';
                    return Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
