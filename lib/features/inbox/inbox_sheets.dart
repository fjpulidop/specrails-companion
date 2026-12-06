import '../../widgets/common.dart';
import 'package:flutter/material.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/inbox_models.dart';
import 'inbox_format.dart';

/// The question a paused run waits on, with a free-text answer. The sheet
/// sends the answer itself so a failure stays visible where the person typed it.
class AnswerSheet extends StatefulWidget {
  final String title;
  final Future<String?> Function() loadQuestion;
  final Future<InboxOutcome> Function(String answer) send;
  const AnswerSheet({super.key, required this.title, required this.loadQuestion, required this.send});

  @override
  State<AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<AnswerSheet> {
  final _controller = TextEditingController();
  late Future<String?> _question = widget.loadQuestion();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final answer = _controller.text.trim();
    if (answer.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final outcome = await widget.send(answer);
    if (!mounted) return;
    switch (outcome) {
      case InboxDone() || InboxStale():
        Navigator.pop(context, outcome);
      case InboxTierOff():
        setState(() {
          _sending = false;
          _error = context.tr('This action is turned off in Desktop settings (Settings ▸ MCP).');
        });
      default:
        setState(() {
          _sending = false;
          _error = context.tr('Could not send the answer. Check the connection and try again.');
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.help_outline, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                AppText('Agent question', style: TextStyle(fontSize: 12, color: colors.textMuted, fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 4),
              Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              FutureBuilder<String?>(
                future: _question,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator()));
                  }
                  if (snap.hasError) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AppText('Could not load the question', style: TextStyle(color: colors.danger)),
                      TextButton.icon(
                        key: const ValueKey('answer-reload'),
                        onPressed: () => setState(() => _question = widget.loadQuestion()),
                        icon: const Icon(Icons.refresh),
                        label: const AppText('Retry'),
                      ),
                    ]);
                  }
                  final question = snap.data;
                  if (question == null) {
                    return AppText('Nothing is waiting for an answer any more.', style: TextStyle(color: colors.textMuted));
                  }
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      key: const ValueKey('answer-question'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: colors.surfaceAlt, borderRadius: BorderRadius.circular(12)),
                      child: SelectableText(question, style: const TextStyle(fontSize: 14, height: 1.4)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('answer-field'),
                      controller: _controller,
                      minLines: 2,
                      maxLines: 6,
                      maxLength: 20000,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(hintText: context.tr('Your answer')),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, key: const ValueKey('answer-error'), style: TextStyle(color: colors.danger, fontSize: 13))),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        key: const ValueKey('answer-send'),
                        onPressed: _controller.text.trim().isEmpty || _sending ? null : _send,
                        icon: _sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send, size: 18),
                        label: const AppText('Send answer'),
                      ),
                    ),
                  ]);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How a run held at its per-run cap should go on.
class RunCapChoice {
  final bool ignore;
  final double? raiseTo;
  const RunCapChoice.ignore() : ignore = true, raiseTo = null;
  const RunCapChoice.raise(double this.raiseTo) : ignore = false;
}

/// Continue without the cap, or raise it above what the run already spent.
class RunCapSheet extends StatefulWidget {
  final InboxOverBudget budget;
  const RunCapSheet({super.key, required this.budget});

  @override
  State<RunCapSheet> createState() => _RunCapSheetState();
}

class _RunCapSheetState extends State<RunCapSheet> {
  late final _controller = TextEditingController(text: suggestedRaise(widget.budget.budgetUsd, widget.budget.spentUsd).toStringAsFixed(2));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? get _amount => double.tryParse(_controller.text.trim().replaceAll(',', '.'));
  bool get _valid {
    final v = _amount;
    return v != null && v.isFinite && (v * 100).round() > (widget.budget.spentUsd * 100).round() && v <= 10000;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText('This run reached its cost cap', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                context.trf('{spent} spent of a {budget} cap.', {'spent': formatUsd(context, widget.budget.spentUsd), 'budget': formatUsd(context, widget.budget.budgetUsd)}),
                key: const ValueKey('runcap-summary'),
                style: TextStyle(color: colors.textMuted),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                key: const ValueKey('runcap-ignore'),
                onPressed: () => Navigator.pop(context, const RunCapChoice.ignore()),
                child: const AppText('Continue without the cap'),
              ),
              const SizedBox(height: 16),
              AppText('Or raise the cap to', style: TextStyle(color: colors.textMuted, fontSize: 12)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('runcap-amount'),
                controller: _controller,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(prefixText: '\$ '),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const ValueKey('runcap-raise'),
                  onPressed: _valid ? () => Navigator.pop(context, RunCapChoice.raise(_amount!)) : null,
                  child: const AppText('Raise and continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
