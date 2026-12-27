import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../models/product.dart';

/// Product visual supporting remote backend `/static/products/...` `imageUrl`
/// with bundled e-commerce product photography and category-themed fallbacks.
class ProductVisual extends StatelessWidget {
  const ProductVisual({
    super.key,
    required this.product,
    this.height = 112,
    this.width,
    this.borderRadius = 14,
  });

  final Product product;
  final double height;
  final double? width;
  final double borderRadius;

  static String _assetPathForKey(String rawKey) {
    final key = rawKey.trim().toLowerCase();
    final mapped = switch (key) {
      'laptop_student' => 'laptop_asus',
      'laptop_budget' => 'laptop_acer',
      _ => key,
    };
    return 'assets/products/$mapped.jpg';
  }

  IconData _iconForProduct(Product p) {
    final key = '${p.imageKey} ${p.name}'.toLowerCase();
    if (key.contains('chair')) return Icons.chair_outlined;
    if (key.contains('table') || key.contains('desk')) {
      return Icons.table_restaurant_outlined;
    }
    if (key.contains('shelf') || key.contains('bookcase')) return Icons.shelves;
    if (key.contains('lamp') || key.contains('light') || key.contains('beacon')) {
      return Icons.lightbulb_outline_rounded;
    }
    if (key.contains('headphone')) return Icons.headphones_rounded;
    if (key.contains('speaker') || key.contains('audio')) {
      return Icons.speaker_outlined;
    }
    if (key.contains('powerbank') || key.contains('power bank')) {
      return Icons.battery_charging_full_rounded;
    }
    if (key.contains('keyboard')) return Icons.keyboard_alt_outlined;
    if (key.contains('webcam')) return Icons.videocam_outlined;
    if (key.contains('scale')) return Icons.scale_outlined;
    if (key.contains('kettle')) return Icons.coffee_maker_outlined;
    if (key.contains('purifier')) return Icons.air_rounded;
    if (key.contains('cooktop')) return Icons.countertops_outlined;
    if (key.contains('iron')) return Icons.iron_outlined;
    if (key.contains('stand') || key.contains('laptop')) {
      return Icons.laptop_mac_rounded;
    }
    if (key.contains('cable') || key.contains('hub')) return Icons.cable_rounded;
    if (key.contains('mat')) return Icons.rectangle_outlined;
    if (key.contains('case')) return Icons.smartphone_rounded;
    return Icons.shopping_bag_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color bg, Color fg) = switch (product.category) {
      'Furniture' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'Lighting' => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      'Electronics' => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      'Home Appliances' || 'Home appliances' => (
          scheme.surfaceContainerHighest,
          scheme.primary,
        ),
      _ => (scheme.surfaceContainerHigh, scheme.secondary),
    };

    final fallbackArtwork = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            _iconForProduct(product),
            size: height * 0.44,
            color: fg,
          ),
          Positioned(
            left: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                product.category,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ),
        ],
      ),
    );

    final resolvedUrl = AppConstants.resolveMediaUrl(product.imageUrl);
    final assetPath = _assetPathForKey(product.imageKey);

    final assetImage = Padding(
      padding: const EdgeInsets.all(6),
      child: Image.asset(
        assetPath,
        width: width,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => fallbackArtwork,
      ),
    );

    Widget wrapStudioFrame(Widget child) {
      return Semantics(
        image: true,
        label: 'Product image of ${product.name}',
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.75),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(borderRadius - 1),
            child: child,
          ),
        ),
      );
    }

    if (resolvedUrl == null) {
      return wrapStudioFrame(assetImage);
    }

    return wrapStudioFrame(
      Padding(
        padding: const EdgeInsets.all(6),
        child: Image.network(
          resolvedUrl,
          width: width,
          height: height,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return Container(
              color: Colors.white,
              alignment: Alignment.center,
              child: const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) => assetImage,
        ),
      ),
    );
  }
}
