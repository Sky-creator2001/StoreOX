import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../data/product_transfer_service.dart';

/// Shows what an import will add and what it will leave alone, and asks
/// whether to go ahead. Returns true when the shopkeeper confirms.
class ProductImportDialog extends StatelessWidget {
  const ProductImportDialog({super.key, required this.plan});

  final ProductImportPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final additions = plan.additions.length;
    final skipped = plan.skipped.length;

    return AlertDialog(
      title: const Text('Import products'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.basename(plan.filePath),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              plan.rowCount == 1
                  ? 'This file holds 1 product.'
                  : 'This file holds ${plan.rowCount} products.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              additions == 0
                  ? 'None of them are new to this shop.'
                  : additions == 1
                  ? '1 will be added.'
                  : '$additions will be added.',
              style: theme.textTheme.bodyMedium,
            ),
            if (skipped > 0) ...[
              const SizedBox(height: 4),
              Text(
                skipped == 1
                    ? '1 is already in your catalogue and will be left as it is.'
                    : '$skipped are already in your catalogue and will be left '
                          'as they are.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Text('Already in the catalogue', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Flexible(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    itemCount: plan.skipped.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final skip = plan.skipped[index];
                      return ListTile(
                        dense: true,
                        title: Text(skip.name),
                        subtitle: Text(
                          'Row ${skip.rowNumber} — ${skip.reason.description}',
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
            if (additions > 0) ...[
              const SizedBox(height: 16),
              Text(
                'Stock quantities in the file are recorded as the opening '
                'balance for the products being added. Nothing already in '
                'your catalogue is changed.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(plan.hasNothingToAdd ? 'Close' : 'Cancel'),
        ),
        if (!plan.hasNothingToAdd)
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              additions == 1 ? 'Add 1 product' : 'Add $additions products',
            ),
          ),
      ],
    );
  }
}
