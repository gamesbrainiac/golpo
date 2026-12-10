import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The page of the full-screen player: it slides up over the tab shell and
/// slides back down when dismissed. With [disableAnimations] (the system
/// reduced-motion setting) it appears and disappears without motion.
CustomTransitionPage<void> playerTransitionPage({
  required LocalKey key,
  required Widget child,
  required bool disableAnimations,
}) {
  return CustomTransitionPage<void>(
    key: key,
    child: child,
    transitionDuration: disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 300),
    reverseTransitionDuration: disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 250),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (disableAnimations) return child;
      return SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
            .animate(
              CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              ),
            ),
        child: child,
      );
    },
  );
}
