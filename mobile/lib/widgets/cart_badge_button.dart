import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/state/app_state.dart';

/// Accessible AppBar shopping cart shortcut announcing exact item count.
class CartBadgeButton extends StatelessWidget {
  const CartBadgeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final count = appState.cartCount;

    return Semantics(
      button: true,
      label: 'Shopping Cart, $count ${count == 1 ? 'item' : 'items'}',
      hint: 'Double tap to open your shopping cart',
      excludeSemantics: true,
      child: IconButton(
        tooltip: 'Open Shopping Cart',
        onPressed: () => Navigator.pushNamed(context, AppConstants.routeCart),
        icon: Badge.count(
          count: count,
          isLabelVisible: count > 0,
          child: const Icon(Icons.shopping_cart_outlined),
        ),
      ),
    );
  }
}
