/// What the agent is doing, in words, from the tool it calls: "Reading a
/// file", "Running a command", "Checking the mission" — never a raw id like
/// `mcp__specrails__specrails_system`. Returns an interface key and its
/// values (`{name}`), so the line reads in the app language.
({String key, Map<String, Object> values}) toolActivity(String raw) {
  final tool = raw.trim();
  final lower = tool.toLowerCase();
  ({String key, Map<String, Object> values}) say(String key, [Map<String, Object> values = const {}]) => (key: key, values: values);

  // MCP tools: `mcp__<server>__<tool>`.
  final mcp = RegExp(r'^mcp__([^_].*?)__(.+)$').firstMatch(tool);
  if (mcp != null) {
    final server = mcp.group(1)!.toLowerCase();
    final name = mcp.group(2)!.toLowerCase();
    if (server.startsWith('specrails') || name.startsWith('specrails_')) {
      final area = name.replaceFirst('specrails_', '').split('_').first;
      return switch (area) {
        'system' || 'overview' || 'guide' => say('Checking Specrails'),
        'missions' || 'mission' => say('Checking the mission'),
        'specs' || 'spec' || 'board' || 'tickets' => say('Looking at the specs'),
        'deliveries' || 'delivery' => say('Looking at the deliveries'),
        'runs' || 'jobs' || 'rails' || 'loops' => say('Checking the runs'),
        'insights' || 'usage' => say('Checking costs and usage'),
        'inbox' => say('Checking what needs you'),
        'projects' || 'project' => say('Looking at the project'),
        'wait' => say('Waiting for the run'),
        _ => say('Using Specrails'),
      };
    }
    return say('Using {name}', {'name': _words(server)});
  }

  // The agents' own tools (Claude, Codex…).
  return switch (lower) {
    'read' || 'read_file' || 'view' || 'cat' || 'open_file' => say('Reading a file'),
    'edit' || 'multiedit' || 'write' || 'apply_patch' || 'str_replace' || 'str_replace_editor' || 'create_file' || 'notebookedit' => say('Editing code'),
    'bash' || 'shell' || 'exec' || 'exec_command' || 'local_shell' || 'run_command' || 'terminal' => say('Running a command'),
    'grep' || 'glob' || 'search' || 'find' || 'ls' || 'list_dir' || 'codebase_search' => say('Searching the code'),
    'webfetch' || 'websearch' || 'web_search' || 'fetch' || 'browse' => say('Looking it up on the web'),
    'task' || 'agent' || 'subagent' || 'spawn_agent' => say('Asking a helper agent'),
    'todowrite' || 'update_plan' || 'todo' || 'plan' => say('Planning the next steps'),
    'skill' || 'load_skill' => say('Loading a skill'),
    'askuserquestion' || 'ask' => say('Preparing a question for you'),
    _ when lower.isEmpty => say('Working'),
    _ => say('Using {name}', {'name': _words(tool)}),
  };
}

/// `specrails_system` → "specrails system"; `WebFetch` → "web fetch".
String _words(String id) => id
    .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
    .replaceAll(RegExp(r'[_\-]+'), ' ')
    .trim()
    .toLowerCase();
