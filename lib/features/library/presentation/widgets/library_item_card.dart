import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/core/widgets/platform_badge.dart';
import 'package:savebox/features/library/domain/entities/saved_item.dart';

/// Card displaying a [SavedItem] in the Library list with quick favorite toggle.
class LibraryItemCard extends StatelessWidget {
  const LibraryItemCard({
    required this.item,
    this.onTap,
    this.onToggleFavorite,
    super.key,
  });

  final SavedItem item;
  final VoidCallback? onTap;
  final VoidCallback? onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String displayTitle =
        item.title.trim().isNotEmpty ? item.title : item.sourceUrl;
    final String? displayCategory = item.category?.trim().isNotEmpty == true
        ? item.category
        : item.aiCategory;
    final String? snippet = item.description?.trim().isNotEmpty == true
        ? item.description
        : item.aiSummary;

    return Card(
      child: InkWell(
        onTap: onTap,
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
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: AppSpacing.xxs,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (displayCategory != null &&
                            displayCategory.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: AppSpacing.xxs,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainer,
                              borderRadius: AppRadius.chip,
                            ),
                            child: Text(
                              displayCategory,
                              style: theme.textTheme.labelMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        if (item.isArchived)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: AppSpacing.xxs,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHigh,
                              borderRadius: AppRadius.chip,
                            ),
                            child: Text(
                              'Archived',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: item.isFavorite
                        ? 'Remove from favorites'
                        : 'Add to favorites',
                    visualDensity: VisualDensity.compact,
                    onPressed: onToggleFavorite,
                    icon: Icon(
                      item.isFavorite ? Icons.favorite : Icons.favorite_border,
                      size: 20,
                      color: item.isFavorite
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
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
              if (snippet != null && snippet.trim().isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  snippet.trim(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: AppSpacing.xxs),
              Text(
                item.sourceUrl,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.primary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (item.hashtags.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: item.hashtags
                      .take(4)
                      .map(
                        (String tag) => Text(
                          tag.startsWith('#') ? tag : '#$tag',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Text(
                    _formatDate(item.savedAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  if (item.authorHandle != null &&
                      item.authorHandle!.trim().isNotEmpty)
                    Expanded(
                      child: Text(
                        '  •  ${item.authorHandle!.trim()}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  else
                    const Spacer(),
                  if (item.editedFields.isNotEmpty) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      'Edited',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatDate(DateTime dateTime) {
    final DateTime local = dateTime.toLocal();
    const List<String> months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[local.month - 1]} ${local.day}, ${local.year}';
  }
}
