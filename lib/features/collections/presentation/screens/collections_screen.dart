import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/supabase/supabase_client_provider.dart';
import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/empty_state_card.dart';
import 'package:savebox/features/auth/application/auth_controller.dart';
import 'package:savebox/features/auth/domain/entities/auth_session_state.dart';
import 'package:savebox/features/collections/application/collections_controller.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';
import 'package:savebox/features/collections/presentation/screens/collection_detail_screen.dart';
import 'package:savebox/features/collections/presentation/widgets/collection_form_dialog.dart';

/// Collections tab supporting custom folder creation, renaming, deletion,
/// and browsing items per collection.
class CollectionsScreen extends ConsumerWidget {
  const CollectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isCloudConfigured = ref.watch(cloudConfiguredProvider);
    final AuthSessionState session = ref.watch(authSessionStateProvider);
    final AsyncValue<List<UserCollection>> collectionsAsync =
        ref.watch(collectionsControllerProvider);

    final bool canManageCloudCollections =
        isCloudConfigured && (!session.isConfigured || session.isAuthenticated);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Collections'),
        actions: [
          if (canManageCloudCollections)
            IconButton(
              tooltip: 'New collection',
              onPressed: () => _handleCreateCollection(context, ref),
              icon: const Icon(Icons.create_new_folder_outlined),
            ),
        ],
      ),
      floatingActionButton: canManageCloudCollections
          ? FloatingActionButton.extended(
              onPressed: () => _handleCreateCollection(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('New Collection'),
            )
          : null,
      body: _buildBody(
        context: context,
        ref: ref,
        isCloudConfigured: isCloudConfigured,
        session: session,
        collectionsAsync: collectionsAsync,
      ),
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required WidgetRef ref,
    required bool isCloudConfigured,
    required AuthSessionState session,
    required AsyncValue<List<UserCollection>> collectionsAsync,
  }) {
    if (!isCloudConfigured) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: const [
          EmptyStateCard(
            icon: Icons.cloud_off_outlined,
            title: 'Cloud collections not configured',
            description:
                'Supply SAVEBOX_SUPABASE_URL and SAVEBOX_SUPABASE_ANON_KEY at build time to create and sync custom collections in Supabase.',
          ),
        ],
      );
    }

    if (session.isConfigured && !session.isAuthenticated) {
      return ListView(
        padding: AppSpacing.pagePadding,
        children: const [
          EmptyStateCard(
            icon: Icons.lock_outline,
            title: 'Sign in to manage collections',
            description:
                'Sign in with your SAVEBOX account to create folders, rename collections, and organize your saved links.',
          ),
        ],
      );
    }

    return collectionsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object error, StackTrace stackTrace) => ListView(
        padding: AppSpacing.pagePadding,
        children: [
          EmptyStateCard(
            icon: Icons.error_outline,
            title: 'Could not load collections',
            description: error.toString(),
            actionLabel: 'Retry',
            onAction: () =>
                ref.read(collectionsControllerProvider.notifier).refresh(),
          ),
        ],
      ),
      data: (List<UserCollection> collections) {
        if (collections.isEmpty) {
          return RefreshIndicator(
            onRefresh: () =>
                ref.read(collectionsControllerProvider.notifier).refresh(),
            child: ListView(
              padding: AppSpacing.pagePadding,
              children: [
                EmptyStateCard(
                  icon: Icons.folder_copy_outlined,
                  title: 'No collections yet',
                  description:
                      'Create folders to group tutorials, recipes, design references, and saved links.',
                  actionLabel: 'Create Collection',
                  onAction: () => _handleCreateCollection(context, ref),
                ),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () =>
              ref.read(collectionsControllerProvider.notifier).refresh(),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              96,
            ),
            itemCount: collections.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
            itemBuilder: (BuildContext context, int index) {
              final UserCollection collection = collections[index];
              return _CollectionCard(
                collection: collection,
                onTap: () => _openDetail(context, collection),
                onRename: () => _handleRenameCollection(context, ref, collection),
                onDelete: () => _handleDeleteCollection(context, ref, collection),
              );
            },
          ),
        );
      },
    );
  }

  void _openDetail(BuildContext context, UserCollection collection) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CollectionDetailScreen(
          collectionId: collection.id,
          initialCollection: collection,
        ),
      ),
    );
  }

  Future<void> _handleCreateCollection(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final CollectionFormValue? formValue =
        await showCollectionFormDialog(context: context);
    if (formValue == null || !context.mounted) {
      return;
    }

    try {
      await ref.read(collectionsControllerProvider.notifier).createCollection(
            name: formValue.name,
            description: formValue.description,
            iconName: formValue.iconName,
            colorHex: formValue.colorHex,
          );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _handleRenameCollection(
    BuildContext context,
    WidgetRef ref,
    UserCollection collection,
  ) async {
    final CollectionFormValue? formValue = await showCollectionFormDialog(
      context: context,
      existing: collection,
    );
    if (formValue == null || !context.mounted) {
      return;
    }

    try {
      await ref.read(collectionsControllerProvider.notifier).updateCollection(
            id: collection.id,
            name: formValue.name,
            description: formValue.description,
            iconName: formValue.iconName,
            colorHex: formValue.colorHex,
          );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _handleDeleteCollection(
    BuildContext context,
    WidgetRef ref,
    UserCollection collection,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('Delete "${collection.name}"?'),
        content: const Text(
          'This removes the collection folder. Your saved items remain in your Library.',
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
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }
}

enum _CollectionCardAction { rename, delete }

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({
    required this.collection,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final UserCollection collection;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Color accent = resolveCollectionColor(
      collection.colorHex,
      colors.primary,
    );
    final String countText = collection.itemCount == 1
        ? '1 item'
        : '${collection.itemCount} items';

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.card,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: AppRadius.card,
                ),
                child: Icon(
                  resolveCollectionIcon(collection.iconName),
                  color: accent,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      collection.name,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (collection.description != null &&
                        collection.description!.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        collection.description!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      countText,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_CollectionCardAction>(
                tooltip: 'More options',
                onSelected: (_CollectionCardAction action) {
                  switch (action) {
                    case _CollectionCardAction.rename:
                      onRename();
                    case _CollectionCardAction.delete:
                      onDelete();
                  }
                },
                itemBuilder: (BuildContext context) => const [
                  PopupMenuItem<_CollectionCardAction>(
                    value: _CollectionCardAction.rename,
                    child: Text('Rename / Edit'),
                  ),
                  PopupMenuItem<_CollectionCardAction>(
                    value: _CollectionCardAction.delete,
                    child: Text('Delete'),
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
