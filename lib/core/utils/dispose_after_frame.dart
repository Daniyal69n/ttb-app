import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Dialog text fields are still on screen for one frame after they close.
/// Disposing their controllers in that frame crashes with a red screen.
void disposeAfterFrame(Iterable<ChangeNotifier> notifiers) {
  final pending = List<ChangeNotifier>.of(notifiers);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    for (final notifier in pending) {
      notifier.dispose();
    }
  });
}

/// Closes a dialog after the keyboard lets go of the text field.
/// Popping while the keyboard is open leaves an inherited widget with
/// dependents and shows a red screen.
void closeDialog<T>(BuildContext context, [T? result]) {
  final navigator = Navigator.of(context);
  final route = ModalRoute.of(context);
  FocusManager.instance.primaryFocus?.unfocus();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (route?.isActive ?? false) navigator.pop(result);
  });
}
