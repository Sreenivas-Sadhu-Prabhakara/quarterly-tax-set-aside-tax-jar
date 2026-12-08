import 'package:flutter/widgets.dart';

import '../data/jar_store.dart';

/// Hands the store down the widget tree and rebuilds the screens above it
/// when the book changes. One [InheritedNotifier] instead of a
/// state-management package: the app has exactly one piece of shared state.
class JarScope extends InheritedNotifier<JarStore> {
  const JarScope({
    required JarStore super.notifier,
    required super.child,
    super.key,
  });

  static JarStore of(BuildContext context) {
    final store = context.dependOnInheritedWidgetOfExactType<JarScope>()?.notifier;
    assert(store != null, 'No JarScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static JarStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<JarScope>();
    assert(scope?.notifier != null, 'No JarScope above this widget');
    return scope!.notifier!;
  }
}
