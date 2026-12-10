import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/features/missions/tool_activity.dart';

void main() {
  test('tools read as what the agent is doing, never as their ids', () {
    expect(toolActivity('mcp__specrails__specrails_system').key, 'Checking Specrails');
    expect(toolActivity('mcp__specrails__specrails_missions').key, 'Checking the mission');
    expect(toolActivity('mcp__specrails-dev__specrails_deliveries').key, 'Looking at the deliveries');
    expect(toolActivity('Read').key, 'Reading a file');
    expect(toolActivity('Bash').key, 'Running a command');
    expect(toolActivity('apply_patch').key, 'Editing code');
    expect(toolActivity('Grep').key, 'Searching the code');
    final other = toolActivity('mcp__github_tools__create_issue');
    expect((other.key, other.values['name']), ('Using {name}', 'github tools'));
    expect(toolActivity('SomeNewTool').values['name'], 'some new tool');
  });
}
