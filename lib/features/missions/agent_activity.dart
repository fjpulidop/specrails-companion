/// What the agent is doing, as Desktop names it ("Terminal", "Reading",
/// "Specs"…), from the tool it called last. Returns an interface key and its
/// values, so that it reads in the app language. [kind]: what Desktop says
/// that the call does, whatever its name; null from one that does not.
/// [agent]: what the sub-agent at work was asked, for a tool that starts one.
({String key, Map<String, Object> values}) agentActivity(String? tool, {String? kind, String? agent}) {
  ({String key, Map<String, Object> values}) say(String key, [Map<String, Object> values = const {}]) => (key: key, values: values);
  final word = const {'read': 'Reading', 'search': 'Searching', 'edit': 'Editing', 'run': 'Terminal', 'web': 'Web', 'agent': 'Agent'}[kind];
  if (word != null) return say(word);
  final name = (tool ?? '').trim();
  if (name.isEmpty || name == '<unnamed>' || name == '<missing>') return say('Thinking…');

  // MCP tools: `mcp__<server>__<tool>` (Claude) or `<server>.<tool>` (Codex).
  final String? mcp = name.startsWith('mcp__')
      ? name.split('__').skip(2).join('__')
      : RegExp(r'^[\w-]+\.[\w-]+$').hasMatch(name) && !name.startsWith('agent.')
      ? name.split('.').last
      : null;
  if (mcp != null) {
    if (!mcp.startsWith('specrails_')) return mcp.isEmpty ? say('MCP tool') : say('MCP · {name}', {'name': mcp});
    return switch (mcp.replaceFirst('specrails_', '')) {
      'specs' => say('Specs'),
      'rails' || 'runs' || 'deliveries' => say('Rails'),
      'overview' || 'integrations' => say('Reading'),
      _ => say('Specrails'),
    };
  }

  return switch (name) {
    'Bash' || 'BashOutput' || 'shell' || 'local_shell' || 'exec' || 'exec_command' || 'commandExecution' || 'run_command' => say('Terminal'),
    'Read' || 'read_file' || 'view' => say('Reading'),
    'Grep' || 'Glob' || 'grep' || 'glob' || 'search' || 'list_dir' => say('Searching'),
    'Write' || 'Edit' || 'MultiEdit' || 'NotebookEdit' || 'apply_patch' || 'fileChange' || 'write_file' || 'replace' => say('Editing'),
    'WebFetch' || 'WebSearch' || 'webSearch' || 'web_search' || 'web_fetch' => say('Web'),
    'Task' || 'Agent' || 'spawnAgent' || 'spawn_agent' || 'agent.spawnAgent' =>
      agent == null || agent.trim().isEmpty ? say('Agent') : say('Agent · {name}', {'name': agent.trim()}),
    _ => say('Working'),
  };
}
