import 'package:material_ui/material_ui.dart';

import 'package:savebox/core/theme/app_spacing.dart';
import 'package:savebox/features/collections/domain/entities/user_collection.dart';

/// Value returned by [showCollectionFormDialog] on submission.
@immutable
class CollectionFormValue {
  const CollectionFormValue({
    required this.name,
    this.description,
    this.iconName,
    this.colorHex,
  });

  final String name;
  final String? description;
  final String? iconName;
  final String? colorHex;
}

/// Curated icon options mapped by persisted `icon_name` keys.
const Map<String, IconData> kCollectionIcons = <String, IconData>{
  'folder': Icons.folder_outlined,
  'bookmark': Icons.bookmark_border,
  'lightbulb': Icons.lightbulb_outline,
  'code': Icons.code,
  'restaurant': Icons.restaurant_outlined,
  'flight': Icons.flight_outlined,
  'palette': Icons.palette_outlined,
  'fitness': Icons.fitness_center_outlined,
};

/// Curated hex accent colors mapped to readable labels for `color_hex`.
const List<String> kCollectionColorHexes = <String>[
  '#3B5BDB',
  '#0CA678',
  '#E64980',
  '#F59F00',
  '#7950F2',
  '#1C7ED6',
];

/// Resolves an [IconData] for a persisted collection [iconName].
IconData resolveCollectionIcon(String? iconName) {
  if (iconName == null) {
    return Icons.folder_outlined;
  }
  return kCollectionIcons[iconName] ?? Icons.folder_outlined;
}

/// Parses a `#RRGGBB` hex color string or falls back to [fallback].
Color resolveCollectionColor(String? colorHex, Color fallback) {
  if (colorHex == null || colorHex.trim().isEmpty) {
    return fallback;
  }
  final String normalized = colorHex.trim().replaceFirst('#', '');
  if (normalized.length != 6) {
    return fallback;
  }
  final int? parsed = int.tryParse('FF$normalized', radix: 16);
  return parsed == null ? fallback : Color(parsed);
}

/// Opens a modal dialog to create a new collection or rename/edit an existing one.
Future<CollectionFormValue?> showCollectionFormDialog({
  required BuildContext context,
  UserCollection? existing,
}) {
  return showDialog<CollectionFormValue>(
    context: context,
    builder: (BuildContext dialogContext) => _CollectionFormDialog(
      existing: existing,
    ),
  );
}

class _CollectionFormDialog extends StatefulWidget {
  const _CollectionFormDialog({this.existing});

  final UserCollection? existing;

  @override
  State<_CollectionFormDialog> createState() => _CollectionFormDialogState();
}

class _CollectionFormDialogState extends State<_CollectionFormDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late String _selectedIconName;
  String? _selectedColorHex;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _descriptionController =
        TextEditingController(text: widget.existing?.description ?? '');
    _selectedIconName = widget.existing?.iconName ?? 'folder';
    _selectedColorHex = widget.existing?.colorHex ?? kCollectionColorHexes.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _submit() {
    final FormState? form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }
    final String trimmedDescription = _descriptionController.text.trim();
    final String? descriptionResult = trimmedDescription.isNotEmpty
        ? trimmedDescription
        : (widget.existing?.description != null ? '' : null);
    Navigator.of(context).pop(
      CollectionFormValue(
        name: _nameController.text.trim(),
        description: descriptionResult,
        iconName: _selectedIconName,
        colorHex: _selectedColorHex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isEditing = widget.existing != null;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(isEditing ? 'Edit collection' : 'New collection'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _nameController,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Collection name',
                  hintText: 'e.g., Design Inspiration',
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a collection name.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _descriptionController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  hintText: 'What do you save here?',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Icon',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: kCollectionIcons.entries.map((
                  MapEntry<String, IconData> entry,
                ) {
                  final bool selected = _selectedIconName == entry.key;
                  return ChoiceChip(
                    label: Icon(
                      entry.value,
                      size: 18,
                      color: selected ? colors.primary : colors.onSurfaceVariant,
                    ),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _selectedIconName = entry.key;
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Color',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: kCollectionColorHexes.map((String hex) {
                  final Color swatch = resolveCollectionColor(hex, colors.primary);
                  final bool selected = _selectedColorHex == hex;
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedColorHex = hex;
                      });
                    },
                    borderRadius: AppRadius.chip,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: swatch,
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(color: colors.onSurface, width: 2.5)
                            : null,
                      ),
                      child: selected
                          ? const Icon(
                              Icons.check,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(isEditing ? 'Save' : 'Create'),
        ),
      ],
    );
  }
}
