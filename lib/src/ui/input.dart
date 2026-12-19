import 'package:flutter/widgets.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

/// Returns `true` when the press was handled. Returning `false` lets the
/// press bubble to the next [ButtonHandlers] above, and finally to
/// [GizletInputScope]'s defaults (D-pad moves focus, A activates).
typedef ButtonHandler = bool Function();

/// Maps Gizlet buttons to handlers for everything below it.
///
/// Flutter's `Actions.maybeInvoke` stops at the first `Actions` widget that
/// maps an intent type, even if that action declines. This widget therefore
/// bubbles unhandled presses to its ancestors itself, and reports handled
/// presses with a non-null result so `GizletInputScope` skips its defaults
/// (otherwise A would both run a handler and activate the focused card).
class ButtonHandlers extends StatelessWidget {
  const ButtonHandlers({super.key, required this.handlers, required this.child});

  final Map<GizletButton, ButtonHandler> handlers;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        GizletButtonIntent: _BubblingButtonAction(handlers, context),
      },
      child: child,
    );
  }
}

class _BubblingButtonAction extends Action<GizletButtonIntent> {
  _BubblingButtonAction(this.handlers, this.outer);

  final Map<GizletButton, ButtonHandler> handlers;
  final BuildContext outer;

  @override
  Object? invoke(GizletButtonIntent intent) {
    final handler = handlers[intent.button];
    if (handler != null && handler()) return true;
    if (!outer.mounted) return null;
    return Actions.maybeInvoke(outer, intent);
  }
}

/// Moves focus into [scope] if it does not already hold it: its remembered
/// child, else its first traversable descendant, else the scope itself.
///
/// Runs after the next frame (and once more after that) so autofocus requests
/// and freshly built subtrees settle first.
void ensureFocusIn(FocusScopeNode scope, {FocusNode? preferred}) {
  void attempt() {
    if (!(scope.context != null)) return;
    if (preferred != null && preferred.context != null && preferred.canRequestFocus) {
      preferred.requestFocus();
      return;
    }
    if (scope.hasFocus && scope.focusedChild != null) return;
    final remembered = scope.focusedChild;
    if (remembered != null &&
        remembered.context != null &&
        remembered.canRequestFocus) {
      remembered.requestFocus();
      return;
    }
    for (final node in scope.traversalDescendants) {
      if (node.canRequestFocus && !node.skipTraversal && node is! FocusScopeNode) {
        node.requestFocus();
        return;
      }
    }
    scope.requestFocus();
  }

  WidgetsBinding.instance.addPostFrameCallback((_) {
    attempt();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (preferred == null && !scope.hasFocus) attempt();
    });
  });
}
