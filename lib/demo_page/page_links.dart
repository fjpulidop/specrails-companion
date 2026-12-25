import 'package:flutter/material.dart';

const _noOtherPages = {
  'en': 'The demo does not open other pages.',
  'es': 'La demo no abre otras páginas.',
  'fr': 'La démo n’ouvre pas d’autres pages.',
  'de': 'Die Demo öffnet keine anderen Seiten.',
  'pt': 'A demonstração não abre outras páginas.',
  'it': 'La demo non apre altre pagine.',
  'zh': '演示不会打开其他页面。',
  'ja': 'デモでは、ほかのページは開きません。',
};

/// What a link to another page answers: the frame of the demo may not open one,
/// and the pull requests of an example lead nowhere. It says so, as a button
/// that does nothing looks broken.
void sayNoOtherPages(Element root, String language) {
  ScaffoldMessengerState? messenger;
  void visit(Element element) {
    if (messenger != null) return;
    if (element is StatefulElement && element.state is ScaffoldMessengerState) {
      messenger = element.state as ScaffoldMessengerState;
      return;
    }
    element.visitChildren(visit);
  }

  visit(root);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(_noOtherPages[language] ?? _noOtherPages['en']!)));
}
