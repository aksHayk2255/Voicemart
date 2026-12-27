import 'package:material_ui/material_ui.dart';

import '../core/utils/formatters.dart';
import '../models/product.dart';
import 'product_visual.dart';

/// Reusable e-commerce product card supporting live discounts, optional ratings,
/// stock availability, and TalkBack-friendly semantics.
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.onViewDetails,
    required this.onSelectProduct,
    this.selectLabel = 'Add to Cart',
    this.compact = false,
  });

  final Product product;
  final VoidCallback onViewDetails;
  final VoidCallback onSelectProduct;
  final String selectLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final effectivePrice = Formatters.inr(product.effectivePriceInr);
    final originalPrice = Formatters.inr(product.priceInr);
    final brandText =
        (product.brand != null && product.brand!.isNotEmpty)
            ? ' by ${product.brand}'
            : '';
    final ratingText = product.rating != null
        ? ', rated ${product.rating!.toStringAsFixed(1)} out of 5'
        : '';
    final discountText = product.hasDiscount
        ? ' (discounted from $originalPrice)'
        : '';

    return Card(
      elevation: 1,
      shadowColor: scheme.shadow.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              label:
                  '${product.name}$brandText, ${product.category}, $effectivePrice$discountText$ratingText, ${product.availability}. ${product.description}',
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProductVisual(
                    product: product,
                    width: compact ? 84 : 100,
                    height: compact ? 84 : 100,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: textTheme.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (product.brand != null &&
                            product.brand!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            product.brand!,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              effectivePrice,
                              style: textTheme.titleLarge?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (product.hasDiscount)
                              Text(
                                originalPrice,
                                style: textTheme.bodySmall?.copyWith(
                                  decoration: TextDecoration.lineThrough,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            if (product.rating != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.star_rounded,
                                    size: 18,
                                    color: Colors.amber.shade700,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    product.rating!.toStringAsFixed(1),
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            if (!product.isAvailable)
                              Chip(
                                label: Text(product.availability),
                                backgroundColor: scheme.errorContainer,
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          product.description,
                          style: textTheme.bodyMedium,
                          maxLines: compact ? 2 : 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'View details for ${product.name}',
                    hint: 'Opens full product specifications and read-aloud view',
                    excludeSemantics: true,
                    child: OutlinedButton(
                      onPressed: onViewDetails,
                      child: const Text('Details'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    button: true,
                    enabled: product.isAvailable,
                    label: product.isAvailable
                        ? '$selectLabel ${product.name} for $effectivePrice'
                        : '${product.name} is currently out of stock',
                    hint: product.isAvailable
                        ? 'Adds this item to your shopping cart'
                        : null,
                    excludeSemantics: true,
                    child: FilledButton(
                      onPressed: product.isAvailable ? onSelectProduct : null,
                      child: Text(
                        product.isAvailable ? selectLabel : 'Out of Stock',
                      ),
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
