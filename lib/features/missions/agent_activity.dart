/// What the agent is doing, as Desktop's activity pill names it ("Terminal",
/// "Reading", "Specs"…), from the tool it called last. Returns an interface
/// key and its values, so the pill reads in the app language. [agent]: what
/// the sub-agent at work was asked, for a tool that starts one.
({String key, Map<String, Object> values}) agentActivity(String? tool, {String? agent}) {
  ({String key, Map<String, Object> values}) say(String key, [Map<String, Object> values = const {}]) => (key: key, values: values);
  final name = (tool ?? '').trim();
  if (name.isEmpty || name == '<unnamed>' || name == '<missing>') return say('Thinking…');

  // MCP tools: `mcp__<server>__<tool>` (Claude) or `<server>.<tool>` (Codex).
  final String? mcp = name.startsWith('mcp__')
      ? name.split('__').skip(2).join('__')
      : RegExp(r'^[\w-]+\.[\w-]+$').hasMatch(name) && !name.startsWith('agent.')
      ? name.split('.').last
      : null;
  if (mcp != null) {
    final area = mcp.replaceFirst('specrails_', '');
    return switch (area) {
      '' => say('MCP tool'),
      'specs' => say('Specs'),
      'rails' || 'runs' || 'deliveries' || 'jobs' || 'loops' => say('Rails'),
      'overview' || 'integrations' || 'code' || 'context' => say('Reading'),
      'search' => say('Searching'),
      'git' => say('Git'),
      _ => say('MCP · {name}', {'name': area}),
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
