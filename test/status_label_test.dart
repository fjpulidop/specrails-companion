import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/widgets/common.dart';

void main() {
  test('status pills read as words, not Desktop identifiers', () {
    expect(statusLabel('in_progress'), 'In progress');
    expect(statusLabel('todo'), 'To Do');
    expect(statusLabel('cancelled'), 'Cancelled');
    expect(statusLabel('on_review'), 'In review');
    expect(statusLabel('waiting_for_merge'), 'waiting for merge');
  });
}
