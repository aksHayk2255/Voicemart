import 'package:material_ui/material_ui.dart';

import '../core/utils/formatters.dart';
import '../models/product.dart';
import 'product_visual.dart';

/// Compact vertical 3-column e-commerce product tile matching the clean white,
/// emerald, and amber-rated card aesthetic of the VoiceMart Assistant UI.
class EcommerceGridCard extends StatelessWidget {
  const EcommerceGridCard({
    super.key,
    required this.product,
    required this.onTap,
    this.highlightText,
  });

  final Product product;
  final VoidCallback onTap;
  final String? highlightText;

  static const Color _emerald = Color(0xFF0D7A5F);
  static const Color _navy = Color(0xFF0F243E);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectivePrice = Formatters.inr(product.effectivePriceInr);
    final originalPrice = Formatters.inr(product.priceInr);
    final savings = product.hasDiscount
        ? Formatters.inr(product.priceInr - product.effectivePriceInr)
        : null;

    final Color emeraldColor = isDark ? scheme.primary : _emerald;
    final Color navyColor = isDark ? scheme.onSurface : _navy;

    final String footerText;
    final Color footerColor;
    if (highlightText != null && highlightText!.trim().isNotEmpty) {
      footerText = highlightText!.trim();
      footerColor = emeraldColor;
    } else if (savings != null) {
      footerText = 'Save $savings';
      footerColor = emeraldColor;
    } else if (product.isAvailable) {
      footerText = 'In Stock';
      footerColor = emeraldColor;
    } else {
      footerText = 'Out of Stock';
      footerColor = scheme.error;
    }

    final semanticLabel = [
      product.name,
      if (product.brand != null && product.brand!.isNotEmpty) product.brand!,
      effectivePrice,
      if (product.hasDiscount) 'was $originalPrice',
      if (product.rating != null) 'rated ${product.rating!.toStringAsFixed(1)} stars',
      footerText,
    ].join(', ');

    return Semantics(
      button: true,
      label: semanticLabel,
      hint: 'Double tap to view product details',
      excludeSemantics: true,
      child: Material(
        color: isDark ? scheme.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark
                    ? scheme.outlineVariant
                    : const Color(0xFFD5E9E2),
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1.05,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            color: isDark
                                ? scheme.surfaceContainerHigh
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: ProductVisual(
                            product: product,
                            height: 112,
                            borderRadius: 10,
                          ),
                        ),
                      ),
                      if (!product.isAvailable)
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Sold Out',
                              style: TextStyle(
                                color: scheme.onErrorContainer,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: navyColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    height: 1.2,
                  ),
                ),
                if (product.brand != null && product.brand!.isNotEmpty)
                  Text(
                    product.brand!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 10.5,
                      height: 1.2,
                    ),
                  ),
                if (product.rating != null) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        size: 13,
                        color: Color(0xFFD97706),
                      ),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(
                          product.reviewCount > 0
                              ? '${product.rating!.toStringAsFixed(1)} (${product.reviewCount})'
                              : product.rating!.toStringAsFixed(1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFB45309),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 3),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      effectivePrice,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: emeraldColor,
                        fontSize: 13,
                      ),
                    ),
                    if (product.hasDiscount)
                      Text(
                        originalPrice,
                        style: textTheme.bodySmall?.copyWith(
                          decoration: TextDecoration.lineThrough,
                          color: scheme.onSurfaceVariant,
                          fontSize: 10.5,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  footerText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: footerColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 10.5,
                    height: 1.2,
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
