import '../../widgets/common.dart';
import '../../core/localization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/desktop_repository.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../deliveries/decision_flow.dart';
import '../explore/explore_chat_screen.dart';
import 'spec_minigames.dart';
import '../../widgets/swipe_back_route.dart';
import '../../widgets/adaptive.dart';

enum SpecMode { quick, explore, raw }

/// Stepped Add-Spec flow, faithful to the desktop app: mode → (model) → (context) →
/// input. Raw skips model/context. Explore hands off to a conversational agent.
class AddSpecFlow extends ConsumerStatefulWidget {
  final String projectId;
  final String projectName;
  const AddSpecFlow({super.key, required this.projectId, required this.projectName});

  @override
  ConsumerState<AddSpecFlow> createState() => _AddSpecFlowState();
}

enum _Step { mode, provider, model, context, text }

enum _Phase { form, creating, done, error }

class _AddSpecFlowState extends ConsumerState<AddSpecFlow> {
  _Step _step = _Step.mode;
  SpecMode _mode = SpecMode.quick;
  DefaultSpecModel? _models;
  String? _model;
  String? _provider;
  List<String> _providers = const [];
  int _presetIndex = 1; // Light (overridden per mode on selection)
  final _text = TextEditingController();
  bool _loadingModels = false;
  _Phase _phase = _Phase.form;
  String? _createError;
  StreamSubscription? _specGenSub;

  @override
  void dispose() {
    _specGenSub?.cancel();
    _text.dispose();
    super.dispose();
  }

  bool get _capQuick => _mode == SpecMode.quick; // Quick caps presets at Max (5 stops)
  bool get _multi => _providers.length > 1;

  void _back() {
    setState(() {
      switch (_step) {
        case _Step.text:
          _step = _mode == SpecMode.raw ? _Step.mode : _Step.context;
          break;
        case _Step.context:
          _step = _Step.model;
          break;
        case _Step.model:
          _step = _multi ? _Step.provider : _Step.mode;
          break;
        case _Step.provider:
          _step = _Step.mode;
          break;
        case _Step.mode:
          Navigator.of(context).maybePop();
      }
    });
  }

  Future<void> _afterMode() async {
    if (_mode == SpecMode.raw) {
      setState(() => _step = _Step.text);
      return;
    }
    // Sensible default scope per mode: Explore NEEDS full repo read (full:true)
    // for the thinking-partner stance, so default it to Rich.
    _presetIndex = _mode == SpecMode.explore ? 3 : 1;
    setState(() => _loadingModels = true);
    final repo = ref.read(repoProvider);
    final info = await repo?.defaultSpecModel(widget.projectId);
    if (!mounted) return;
    _providers = info?.providers ?? const [];
    if (_multi) {
      setState(() {
        _loadingModels = false;
        _step = _Step.provider;
      });
    } else {
      _provider = _providers.isNotEmpty ? _providers.first : null;
      setState(() {
        _models = info;
        _model = info?.model ?? (info?.allowed.isNotEmpty == true ? info!.allowed.first.value : null);
        _loadingModels = false;
        _step = _Step.model;
      });
    }
  }

  Future<void> _selectProvider(String p) async {
    setState(() {
      _provider = p;
      _loadingModels = true;
      _step = _Step.model;
    });
    final info = await ref.read(repoProvider)?.defaultSpecModel(widget.projectId, provider: p);
    if (!mounted) return;
    setState(() {
      _models = info;
      _model = info?.model ?? (info?.allowed.isNotEmpty == true ? info!.allowed.first.value : null);
      _loadingModels = false;
    });
  }

  String? get _engine => _multi ? _provider : null;

  Future<void> _submitQuickOrRaw() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _phase = _Phase.creating);

    // Raw is synchronous on the desktop — the ticket exists when the POST returns.
    if (_mode == SpecMode.raw) {
      final res = await repo.rawSpec(widget.projectId, text);
      if (!mounted) return;
      ref.invalidate(ticketsProvider(widget.projectId));
      res.ok ? _markDone() : _markError(res.error);
      return;
    }

    // Quick spends AI: Desktop's preview (forecast) and the person's yes come
    // first. The call only ACCEPTS the request (pending + request id); the spec
    // is finished when spec_gen_done arrives on WS.
    String? failure;
    final env = await runMcpOffer(
      context,
      ref,
      specRequestOffer(widget.projectId, text, label: context.tr('Create spec'), model: _model ?? 'sonnet', scope: kScopePresets[_presetIndex].scope, engine: _engine),
      quiet: true,
      onFailure: (message, _) => failure = message,
    );
    if (!mounted) return;
    if (env == null) {
      // Backed out of the preview: the request stays in the form.
      setState(() => _phase = _Phase.form);
      return;
    }
    final request = env.data['request'];
    if (!env.ok) {
      _markError(failure ?? 'Could not start generation');
    } else if (env.data['status'] == 'failed') {
      _markError('${env.data['error'] ?? 'Generation failed'}');
    } else if (env.data['status'] == 'done' || env.data['ref'] != null) {
      ref.invalidate(ticketsProvider(widget.projectId));
      _markDone();
    } else if (request is String && request.isNotEmpty) {
      _watchSpecGen(request);
    } else {
      _markError('Could not start generation');
    }
  }

  void _watchSpecGen(String requestId) {
    final mgr = ref.read(connectionManagerProvider);
    _specGenSub = mgr?.messages.listen((m) {
      if (m['requestId'] != requestId) return;
      final type = (m['type'] ?? '').toString();
      if (type == 'spec_gen_done') {
        ref.invalidate(ticketsProvider(widget.projectId));
        _markDone();
      } else if (type == 'spec_gen_error') {
        _markError((m['error'] ?? 'Generation failed').toString());
      }
    });
    // Safety net: if no terminal event arrives, don't hang on the spinner forever.
    Future.delayed(const Duration(seconds: 180), () {
      if (mounted && _phase == _Phase.creating) _markError('Timed out waiting for the spec');
    });
  }

  void _markDone() {
    _specGenSub?.cancel();
    if (!mounted) return;
    setState(() => _phase = _Phase.done);
    Future.delayed(const Duration(milliseconds: 1500), () { if (mounted) Navigator.of(context).pop(); });
  }

  void _markError(String? e) {
    _specGenSub?.cancel();
    if (!mounted) return;
    setState(() {
      _phase = _Phase.error;
      _createError = e;
    });
  }

  void _startExplore() {
    Navigator.of(context).pushReplacement(AppPageRoute(
      builder: (_) => ExploreChatScreen(
        projectId: widget.projectId,
        projectName: widget.projectName,
        model: _model ?? 'sonnet',
        engine: _engine,
        scope: kScopePresets[_presetIndex].scope,
        seedIdea: _text.text.trim().isEmpty ? null : _text.text.trim(),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final titles = {_Step.mode: 'Add spec', _Step.provider: 'Choose engine', _Step.model: 'Choose model', _Step.context: 'Context awareness', _Step.text: _mode == SpecMode.raw ? 'Raw spec' : 'Describe the spec'};
    final busy = _phase == _Phase.creating || _phase == _Phase.done;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppNavBar(floating: true, 
          leading: busy ? const SizedBox.shrink() : IconButton(tooltip: MaterialLocalizations.of(context).backButtonTooltip, icon: const BackButtonIcon(), onPressed: _back),
          title: AppText(_phase == _Phase.form ? titles[_step]! : 'Creating spec'),
        ),
        body: SafeArea(child: ReadableWidth(child: _body())),
      ),
    );
  }

  Widget _body() {
    switch (_phase) {
      case _Phase.creating:
        return _creatingView();
      case _Phase.done:
        return _doneView();
      case _Phase.error:
        return _errorView();
      case _Phase.form:
        break;
    }
    switch (_step) {
      case _Step.mode:
        return _modeStep();
      case _Step.provider:
        return _loadingModels ? const Center(child: CircularProgressIndicator()) : _providerStep();
      case _Step.model:
        return _loadingModels ? const Center(child: CircularProgressIndicator()) : _modelStep();
      case _Step.context:
        return _contextStep();
      case _Step.text:
        return _textStep();
    }
  }

  Widget _creatingView() {
    final quick = _mode == SpecMode.quick;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2.4)),
            const SizedBox(width: 12),
            Flexible(child: AppText(quick ? 'Generating your spec…' : 'Creating your spec…', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          ]),
          const SizedBox(height: 6),
          AppText(quick ? 'The AI is drafting it — play while you wait 🎮' : 'Saving your spec…',
              textAlign: TextAlign.center, style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
        ]),
      ),
      const Divider(height: 1),
      const Expanded(child: SpecMinigames()),
    ]);
  }

  Widget _doneView() {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutBack,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: context.colors.success.withValues(alpha: 0.16), shape: BoxShape.circle),
            child: Icon(Icons.check_rounded, color: context.colors.success, size: 48),
          ),
        ),
        const SizedBox(height: 18),
        const AppText('Spec created', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: context.colors.danger.withValues(alpha: 0.16), shape: BoxShape.circle),
            child: Icon(Icons.close_rounded, color: context.colors.danger, size: 48),
          ),
          const SizedBox(height: 18),
          const AppText("Couldn't create the spec", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          AppText(_createError ?? 'Unknown error', textAlign: TextAlign.center, style: TextStyle(color: context.colors.textMuted, fontSize: 13)),
          const SizedBox(height: 24),
          FilledButton(onPressed: () => setState(() => _phase = _Phase.form), child: const AppText('Try again')),
        ]),
      ),
    );
  }

  Widget _modeStep() {
    Widget tile(SpecMode m, IconData icon, String title, String subtitle) => Card(
          child: ListTile(
            leading: Icon(icon, color: context.colors.primary),
            title: AppText(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: AppText(subtitle, style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
            trailing: Icon(Icons.chevron_right, color: context.colors.textMuted),
            onTap: () { _mode = m; _afterMode(); },
          ),
        );
    return ListView(padding: const EdgeInsets.all(8), children: [
      Padding(padding: EdgeInsets.all(12), child: AppText('How do you want to create this spec?', style: TextStyle(color: context.colors.textMuted))),
      tile(SpecMode.quick, Icons.bolt, 'Quick', 'AI expands your idea into a full spec'),
      tile(SpecMode.explore, Icons.forum_outlined, 'Explore', 'Shape it through a conversation with the agent'),
      tile(SpecMode.raw, Icons.edit_note, 'Raw', 'No AI — your text verbatim, instant and free'),
    ]);
  }

  Widget _providerStep() {
    const labels = {'claude': 'Claude', 'codex': 'Codex'};
    const icons = {'claude': Icons.auto_awesome, 'codex': Icons.terminal};
    const subs = {'claude': 'Anthropic Claude Code', 'codex': 'OpenAI Codex CLI'};
    return ListView(padding: const EdgeInsets.all(8), children: [
      Padding(padding: EdgeInsets.all(12), child: AppText('This project has both engines installed. Which should run it?', style: TextStyle(color: context.colors.textMuted))),
      for (final p in _providers)
        Card(
          child: ListTile(
            leading: Icon(icons[p] ?? Icons.smart_toy, color: context.colors.primary),
            title: Text(labels[p] ?? p, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(subs[p] ?? p, style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
            trailing: Icon(Icons.chevron_right, color: context.colors.textMuted),
            onTap: () => _selectProvider(p),
          ),
        ),
    ]);
  }

  Widget _modelStep() {
    final models = _models;
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(8), children: [
          Padding(padding: EdgeInsets.all(12), child: AppText('Which model should run it?', style: TextStyle(color: context.colors.textMuted))),
          for (final m in models?.allowed ?? const <SpecModelOption>[])
            Card(
              color: _model == m.value ? context.colors.primary.withValues(alpha: 0.14) : null,
              child: ListTile(
                title: Text(m.label, style: TextStyle(color: _model == m.value ? context.colors.primary : null, fontWeight: _model == m.value ? FontWeight.w600 : null)),
                trailing: _model == m.value ? Icon(Icons.check_circle, color: context.colors.primary) : null,
                onTap: () => setState(() => _model = m.value),
              ),
            ),
        ]),
      ),
      _nextBar('Next', () => setState(() => _step = _Step.context)),
    ]);
  }

  Widget _contextStep() {
    final presets = _capQuick ? kScopePresets.sublist(0, 5) : kScopePresets;
    if (_presetIndex >= presets.length) _presetIndex = presets.length - 1;
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(8), children: [
          Padding(padding: EdgeInsets.all(12), child: AppText('How much context should the agent load? More context = better specs, higher cost.', style: TextStyle(color: context.colors.textMuted, fontSize: 13))),
          for (var i = 0; i < presets.length; i++)
            Card(
              color: i == _presetIndex ? context.colors.primary.withValues(alpha: 0.14) : null,
              child: ListTile(
                title: Text(presets[i].id, style: TextStyle(fontWeight: FontWeight.w600, color: i == _presetIndex ? context.colors.primary : null)),
                subtitle: Text(presets[i].blurb, style: TextStyle(fontSize: 12, color: context.colors.textMuted)),
                trailing: i == _presetIndex ? Icon(Icons.check_circle, color: context.colors.primary) : null,
                onTap: () => setState(() => _presetIndex = i),
              ),
            ),
        ]),
      ),
      _nextBar(_mode == SpecMode.explore ? 'Start conversation' : 'Next', () {
        if (_mode == SpecMode.explore) {
          _startExplore();
        } else {
          setState(() => _step = _Step.text);
        }
      }),
    ]);
  }

  Widget _textStep() {
    return Column(children: [
      // Raw is AI-free by design (mirrors Specrails Desktop: its Add Spec modal hides the
      // engine/model selectors too). Say so, instead of leaving the user to
      // wonder where the model picker went.
      if (_mode == SpecMode.raw)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: context.colors.info.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.colors.info.withValues(alpha: 0.30)),
          ),
          child: Row(children: [
            Icon(Icons.info_outline, size: 16, color: context.colors.info),
            SizedBox(width: 8),
            Expanded(
              child: AppText(
                'Raw mode uses no AI — your text becomes the spec verbatim. '
                'No engine or model to choose: it is instant and free.',
                style: TextStyle(fontSize: 12, color: context.colors.textMuted, height: 1.35),
              ),
            ),
          ]),
        ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _text,
            maxLines: null,
            expands: true,
            autofocus: true,
            textAlignVertical: TextAlignVertical.top,
            decoration: InputDecoration(
              hintText: context.tr(_mode == SpecMode.raw ? 'Write the spec text…' : 'Describe what you want…'),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
      ),
      _nextBar('Create spec', _submitQuickOrRaw),
    ]);
  }

  Widget _nextBar(String label, VoidCallback? onTap) => Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: onTap, child: AppText(label)),
        ),
      );
}
