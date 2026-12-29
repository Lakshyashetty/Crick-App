import 'package:flutter/widgets.dart';

/// Disposes [notifiers] when the sheet or dialog around [child] is really gone.
///
/// `await showModalBottomSheet(...)` returns as soon as the sheet starts to
/// close, while its text fields are still on screen for the closing animation.
/// Disposing their controllers at that point crashes the page.
class DisposeOnClose extends StatefulWidget {
  const DisposeOnClose({
    super.key,
    required this.notifiers,
    required this.child,
  });

  final List<ChangeNotifier> notifiers;
  final Widget child;

  @override
  State<DisposeOnClose> createState() => _DisposeOnCloseState();
}

class _DisposeOnCloseState extends State<DisposeOnClose> {
  @override
  void dispose() {
    for (final notifier in widget.notifiers) {
      notifier.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
