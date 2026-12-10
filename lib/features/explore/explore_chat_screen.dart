import '../../core/localization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../widgets/adaptive.dart';

/// Explore Spec as a conversational agent — the mobile twin of the desktop app's Explore
/// chat. Streams the assistant over WS, surfaces the live structured spec-draft,
/// and commits it to a ticket.
class ExploreChatScreen extends ConsumerStatefulWidget {
  final String projectId;
  final String projectName;
  final String model;
  final String? engine;
  final ContextScope scope;
  final String? seedIdea;
  const ExploreChatScreen({
    super.key,
    required this.projectId,
    required this.projectName,
    required this.model,
    this.engine,
    required this.scope,
    this.seedIdea,
  });

  @override
  ConsumerState<ExploreChatScreen> createState() => _ExploreChatScreenState();
}

class _ExploreChatScreenState extends ConsumerState<ExploreChatScreen> {
  String? _cid;
  String? _fatalError;
  final List<ChatMessage> _messages = [];
  SpecDraft? _draft;
  bool _streaming = false;
  bool _committing = false;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final repo = ref.read(repoProvider);
    final res = await repo?.createConversation(widget.projectId, model: widget.model, scope: widget.scope, engine: widget.engine);
    if (!mounted) return;
    if (res?.id == null) {
      setState(() => _fatalError = res?.error ?? 'Could not start the conversation');
      return;
    }
    _cid = res!.id;
    final mgr = ref.read(connectionManagerProvider);
    _sub = mgr?.messages.listen(_onWs);
    if ((widget.seedIdea ?? '').isNotEmpty) {
      _send(widget.seedIdea!);
    } else {
      setState(() {}); // render the empty conversation
    }
  }

  void _onWs(Map<String, dynamic> m) {
    if (m['conversationId'] != _cid) return;
    final type = (m['type'] ?? '').toString();
    switch (type) {
      case 'chat_stream':
        final delta = (m['delta'] ?? '').toString();
        setState(() {
          final last = _messages.isNotEmpty ? _messages.last : null;
          if (last != null && last.role == 'assistant' && last.streaming) {
            last.text += delta;
          } else {
            _messages.add(ChatMessage(role: 'assistant', text: delta, streaming: true));
          }
        });
        _autoScroll();
        break;
      case 'chat_done':
        setState(() {
          _streaming = false;
          if (_messages.isNotEmpty && _messages.last.role == 'assistant') {
            final full = (m['fullText'] ?? _messages.last.text).toString();
            _messages[_messages.length - 1] = ChatMessage(role: 'assistant', text: full, streaming: false);
          }
        });
        _autoScroll();
        break;
      case 'spec_draft.update':
        setState(() => _draft = SpecDraft.fromJson(m));
        break;
      case 'chat_error':
        final err = (m['error'] ?? '').toString();
        setState(() => _streaming = false);
        if (err != 'aborted' && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${context.tr('Agent error')}: $err'), backgroundColor: context.colors.danger));
        }
        break;
    }
  }

  void _send(String text) {
    final t = text.trim();
    if (t.isEmpty || _cid == null || _streaming) return;
    setState(() {
      _messages.add(ChatMessage(role: 'user', text: t));
      _streaming = true;
      _input.clear();
    });
    _autoScroll();
    ref.read(repoProvider)?.sendMessage(widget.projectId, _cid!, t).then((res) {
      if (!res.ok && mounted) {
        setState(() => _streaming = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${context.tr('Send failed')}: ${context.tr(res.error ?? '')}'), backgroundColor: context.colors.danger));
      }
    });
  }

  Future<void> _interrupt() async {
    if (_cid != null) await ref.read(repoProvider)?.interruptStream(widget.projectId, _cid!);
    if (mounted) setState(() => _streaming = false);
  }

  Future<void> _commit() async {
    final d = _draft;
    if (d == null || !d.committable || _cid == null) return;
    setState(() => _committing = true);
    final repo = ref.read(repoProvider);
    final res = await repo?.commitFromDraft(
      widget.projectId,
      conversationId: _cid!,
      title: d.title!,
      description: d.description,
      priority: d.priority ?? 'medium',
      labels: d.labels,
      acceptanceCriteria: d.acceptanceCriteria,
    );
    if (!mounted) return;
    ref.invalidate(ticketsProvider(widget.projectId));
    setState(() => _committing = false);
    final ok = res?.ok ?? false;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? context.tr('Spec created from conversation') : '${context.tr('Commit failed')}: ${context.tr(res?.error ?? 'unknown')}'),
      backgroundColor: ok ? null : context.colors.danger,
    ));
    if (ok) Navigator.of(context).pop();
  }

  void _autoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    if (_cid != null && _streaming) ref.read(repoProvider)?.interruptStream(widget.projectId, _cid!);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_fatalError != null) {
      return Scaffold(
        appBar: AppNavBar(floating: true, title: const AppText('Explore')),
        body: Center(child: Padding(padding: const EdgeInsets.all(24), child: AppText(_fatalError!, textAlign: TextAlign.center, style: TextStyle(color: context.colors.danger)))),
      );
    }
    final d = _draft;
    return Scaffold(
      appBar: AppNavBar(floating: true, 
        title: const AppText('Explore spec'),
        actions: [
          if (d != null && d.committable)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: _committing ? null : _commit,
                icon: const Icon(Icons.check, size: 18),
                label: AppText(_committing ? '…' : 'Create'),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (d != null) _DraftPanel(draft: d),
          Expanded(
            child: _cid == null
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.length,
                    itemBuilder: (_, i) => _Bubble(msg: _messages[i]),
                  ),
          ),
          if (d != null && d.chips.isNotEmpty) _Chips(chips: d.chips, onTap: _send),
          _inputBar(),
        ],
      ),
    );
  }

  Widget _inputBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: _streaming ? null : _send,
              decoration: InputDecoration(
                hintText: context.tr(_streaming ? 'Agent is thinking…' : 'Message the agent…'),
                border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _streaming
              ? IconButton.filled(tooltip: context.tr('Stop'), onPressed: _interrupt, icon: const Icon(Icons.stop), style: IconButton.styleFrom(backgroundColor: context.colors.danger))
              : IconButton.filled(tooltip: context.tr('Send'), onPressed: () => _send(_input.text), icon: const Icon(Icons.arrow_upward)),
        ]),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage msg;
  const _Bubble({required this.msg});
  @override
  Widget build(BuildContext context) {
    final isUser = msg.role == 'user';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 7),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        // Relative to the conversation's own width (capped), not the whole screen.
        constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * 0.85).clamp(0, 620)),
        decoration: BoxDecoration(
          color: isUser ? context.colors.primary.withValues(alpha: 0.18) : context.colors.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isUser ? 16 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 16),
          ),
        ),
        child: isUser
            ? Text(msg.text)
            : (msg.text.isEmpty && msg.streaming
                ? SizedBox(width: 28, child: Text('…', style: TextStyle(color: context.colors.textMuted)))
                : MarkdownBody(data: msg.text, shrinkWrap: true, softLineBreak: true)),
      ),
    );
  }
}

class _DraftPanel extends StatelessWidget {
  final SpecDraft draft;
  const _DraftPanel({required this.draft});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.primary.withValues(alpha: 0.3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.description_outlined, size: 16, color: context.colors.primary),
          const SizedBox(width: 6),
          Text(context.tr('Live draft').toUpperCase(), style: TextStyle(fontSize: 10, letterSpacing: 1, color: context.colors.textMuted)),
          const Spacer(),
          if (draft.ready)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: context.colors.success.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
              child: AppText('ready', style: TextStyle(color: context.colors.success, fontSize: 11)),
            ),
        ]),
        const SizedBox(height: 6),
        Text(draft.title ?? '(untitled)', style: const TextStyle(fontWeight: FontWeight.w700)),
        if ((draft.priority ?? '').isNotEmpty) Text(draft.priority!, style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
      ]),
    );
  }
}

class _Chips extends StatelessWidget {
  final List<String> chips;
  final void Function(String) onTap;
  const _Chips({required this.chips, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (final c in chips)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ActionChip(label: Text(c, overflow: TextOverflow.ellipsis), onPressed: () => onTap(c)),
            ),
        ],
      ),
    );
  }
}
