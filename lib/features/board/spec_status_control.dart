import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

const specStatuses = {
  'draft': 'Draft',
  'todo': 'To Do',
  'in_progress': 'In Progress',
  'on_review': 'On Review',
  'done': 'Done',
  'cancelled': 'Cancelled',
};

class SpecStatusControl extends ConsumerStatefulWidget {
  final String projectId, status;
  final int ticketId;
  const SpecStatusControl({
    super.key,
    required this.projectId,
    required this.ticketId,
    required this.status,
  });
  @override
  ConsumerState<SpecStatusControl> createState() => _SpecStatusControlState();
}

class _SpecStatusControlState extends ConsumerState<SpecStatusControl> {
  bool busy = false;
  String? saved;
  @override
  void didUpdateWidget(SpecStatusControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status ||
        oldWidget.ticketId != widget.ticketId) {
      saved = null;
    }
  }

  Future<void> change() async {
    if (busy || demoGuard(context, ref)) return;
    final current = saved ?? widget.status;
    final next = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: AppText(
                  'Change status',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              for (final entry in specStatuses.entries)
                ListTile(
                  title: AppText(entry.value),
                  selected: entry.key == current,
                  trailing: entry.key == current
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(context, entry.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (next == null || next == current || !mounted) return;
    setState(() => busy = true);
    bool ok = false;
    try {
      ok =
          await ref
              .read(repoProvider)
              ?.patchTicket(widget.projectId, widget.ticketId, status: next) ??
          false;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      busy = false;
      if (ok) saved = next;
    });
    if (ok) ref.invalidate(ticketsProvider(widget.projectId));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: AppText(
          ok ? 'Status updated' : 'Could not update status. Try again.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: busy ? null : change,
    style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
    icon: busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.swap_vert, size: 20),
    label: AppText(specStatuses[saved ?? widget.status] ?? widget.status),
  );
}
