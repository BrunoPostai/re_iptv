import 'package:flutter/widgets.dart';

/// Marks the screens drawn beside the desktop's side menu, as opposed to the
/// same screens opened over it. Nothing under a pushed route can see it, so a
/// screen gets its back button and logo back as soon as it stands on its own.
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>() != null;

  @override
  bool updateShouldNotify(ShellScope oldWidget) => false;
}
