import 'package:flutter/widgets.dart';

export 'cursor_native.dart' if (dart.library.js_interop) 'cursor_web.dart';

/// Lets go of the text box that has the cursor, if one has it.
void leaveTextBox() {
  final focus = FocusManager.instance.primaryFocus;
  if (focus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) focus!.unfocus();
}
