import 'package:flutter/widgets.dart';

/// Page-local help, separate from device state and operation results.
class HoverTipHost extends InheritedWidget {
  const HoverTipHost({
    super.key,
    required this.controller,
    this.enabled = true,
    required super.child,
  });
  final ValueNotifier<String?> controller;
  final bool enabled;
  static ValueNotifier<String?>? maybeOf(BuildContext context) {
    final host = context.dependOnInheritedWidgetOfExactType<HoverTipHost>();
    return host?.enabled == true ? host!.controller : null;
  }

  @override
  bool updateShouldNotify(HoverTipHost oldWidget) =>
      controller != oldWidget.controller || enabled != oldWidget.enabled;
}

class HoverTipController extends ValueNotifier<String?> {
  HoverTipController() : super(null);
  bool _disposed = false;
  @override
  set value(String? next) {
    if (!_disposed) super.value = next;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
