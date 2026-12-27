import 'package:material_ui/material_ui.dart';

/// Clean 4-tab white bottom navigation bar matching the VoiceMart Assistant UI
/// with emerald active state and a bag count badge.
class FloatingEcommerceNav extends StatelessWidget {
  const FloatingEcommerceNav({
    super.key,
    required this.cartCount,
    required this.onHomeTap,
    required this.onPlanTap,
    required this.onExploreTap,
    required this.onAccountTap,
    required this.onCartTap,
    required this.onVoiceAssistantTap,
    this.activeIndex = 0,
  });

  final int cartCount;
  final VoidCallback onHomeTap;
  final VoidCallback onPlanTap;
  final VoidCallback onExploreTap;
  final VoidCallback onAccountTap;
  final VoidCallback onCartTap;
  final VoidCallback onVoiceAssistantTap;
  final int activeIndex;

  static const Color _emerald = Color(0xFF0D7A5F);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color activeColor = isDark ? scheme.primary : _emerald;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? scheme.surface : Colors.white,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavPillItem(
                icon: activeIndex == 0
                    ? Icons.home_rounded
                    : Icons.home_outlined,
                label: 'Home',
                active: activeIndex == 0,
                activeColor: activeColor,
                onTap: onHomeTap,
              ),
              _NavPillItem(
                icon: Icons.mic_rounded,
                label: 'Voice AI',
                active: activeIndex == 1,
                activeColor: activeColor,
                onTap: onVoiceAssistantTap,
              ),
              _NavPillItem(
                icon: Icons.shopping_bag_outlined,
                label: 'Bag',
                active: activeIndex == 2,
                activeColor: activeColor,
                badgeCount: cartCount,
                onTap: onCartTap,
              ),
              _NavPillItem(
                icon: Icons.person_outline_rounded,
                label: 'Profile',
                active: activeIndex == 3,
                activeColor: activeColor,
                onTap: onAccountTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavPillItem extends StatelessWidget {
  const _NavPillItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? activeColor : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: active,
      label: badgeCount > 0 ? '$label, $badgeCount items' : label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minWidth: 56, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 22, color: fg),
                  if (badgeCount > 0)
                    Positioned(
                      right: -8,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: activeColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
