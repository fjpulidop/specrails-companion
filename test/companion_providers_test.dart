import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/data/models.dart';

void main() {
  test('the Companion offers only Claude and Codex, in Desktop order', () {
    expect(companionProviders(['gemini', 'codex', 'kimi', 'claude']), ['codex', 'claude']);
    expect(Project.fromJson({'id': 'p', 'name': 'P', 'providers': ['claude', 'gemini', 'kimi']}).providers, ['claude']);
    expect(companionProviders(null), isEmpty);
  });
}
