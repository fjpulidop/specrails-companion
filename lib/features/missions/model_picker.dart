import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/mission_models.dart';
import '../../data/mission_repository.dart';
import '../../widgets/adaptive.dart';
import 'missions_screen.dart' show effortLabel;

/// The engine a mission runs on: provider (Claude, Codex…), model (null =
/// the provider's default) and reasoning effort (null = default).
class ModelChoice {
  final String provider;
  final String? model, effort;
  const ModelChoice(this.provider, {this.model, this.effort});

  @override
  bool operator ==(Object other) =>
      other is ModelChoice && other.provider == provider && other.model == model && other.effort == effort;

  @override
  int get hashCode => Object.hash(provider, model, effort);

  @override
  String toString() => 'ModelChoice($provider, model: $model, effort: $effort)';
}

/// "Claude", "Codex": how a provider reads in the interface.
String providerLabel(String provider) =>
    provider.isEmpty ? provider : provider[0].toUpperCase() + provider.substring(1);

/// The short label a model chip shows: "Claude · Opus" or "Codex · default".
String modelChipLabel(BuildContext context, ModelChoice choice, {String? modelLabel}) {
  final model = modelLabel ?? choice.model;
  // The provider's default needs no words: "Claude" alone.
  return model == null ? providerLabel(choice.provider) : '${providerLabel(choice.provider)} · $model';
}

/// Picks provider, model and effort from Desktop's catalog, in a sheet: the
/// providers as a segmented control, the models as a checked list, the efforts
/// as chips. Returns the choice on Done, null when dismissed.
Future<ModelChoice?> showModelPicker(
  BuildContext context, {
  required MissionRepository repository,
  required List<String> providers,
  required ModelChoice current,
}) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<ModelChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
    builder: (_) => _ModelPicker(
      repository: repository,
      providers: providers.isEmpty ? [current.provider] : providers,
      current: current,
    ),
  );
}

class _ModelPicker extends StatefulWidget {
  final MissionRepository repository;
  final List<String> providers;
  final ModelChoice current;
  const _ModelPicker({required this.repository, required this.providers, required this.current});
  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  late String _provider = widget.providers.contains(widget.current.provider) ? widget.current.provider : widget.providers.first;
  late String? _model = widget.current.model;
  late String? _effort = widget.current.effort;

  /// Each provider's catalog, read once per sheet.
  final _catalogs = <String, ({List<Map<String, dynamic>> models, List<String> efforts})>{};
  final _failed = <String>{};

  @override
  void initState() {
    super.initState();
    _load(_provider);
  }

  Future<void> _load(String provider) async {
    if (_catalogs.containsKey(provider)) return;
    try {
      final catalog = await widget.repository.models(provider);
      final models = missionRows(catalog['models']).where((row) => row['value'] is String).toList();
      final efforts = [for (final e in (catalog['efforts'] is List ? catalog['efforts'] as List : const [])) '$e'];
      if (mounted) setState(() => _catalogs[provider] = (models: models, efforts: efforts));
    } catch (_) {
      if (mounted) setState(() => _failed.add(provider));
    }
  }

  void _pickProvider(String provider) {
    if (provider == _provider) return;
    HapticFeedback.selectionClick();
    setState(() {
      _provider = provider;
      // A model and effort belong to their provider.
      final same = provider == widget.current.provider;
      _model = same ? widget.current.model : null;
      _effort = same ? widget.current.effort : null;
    });
    _load(provider);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    final catalog = _catalogs[_provider];
    final failed = _failed.contains(_provider);
    final check = Icon(apple ? CupertinoIcons.checkmark_alt : Icons.check, color: c.primary, size: 20);

    Widget modelRow(String? value, String label, {String? detail}) => AppListTile(
      key: ValueKey('model-option-${value ?? 'default'}'),
      navigates: false,
      title: Text(label),
      subtitle: detail == null ? null : Text(detail),
      trailing: _model == value ? check : const SizedBox(width: 20),
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _model = value);
      },
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      minChildSize: .4,
      maxChildSize: .92,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                Expanded(child: AppText('Model', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4))),
                TextButton(
                  key: const ValueKey('model-done'),
                  onPressed: () => Navigator.pop(context, ModelChoice(_provider, model: _model, effort: _effort)),
                  child: AppText('Done', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          if (widget.providers.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: apple
                    ? CupertinoSlidingSegmentedControl<String>(
                        key: const ValueKey('model-provider'),
                        groupValue: _provider,
                        onValueChanged: (v) => v == null ? null : _pickProvider(v),
                        children: {
                          for (final p in widget.providers)
                            p: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(providerLabel(p), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                        },
                      )
                    : SegmentedButton<String>(
                        key: const ValueKey('model-provider'),
                        showSelectedIcon: false,
                        segments: [for (final p in widget.providers) ButtonSegment(value: p, label: Text(providerLabel(p)))],
                        selected: {_provider},
                        onSelectionChanged: (v) => _pickProvider(v.first),
                      ),
              ),
            ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                AppListSection(
                  footer: failed ? context.tr('Models unavailable. Desktop will use the provider default.') : null,
                  children: [
                    modelRow(null, context.tr('Provider default')),
                    if (catalog == null && !failed)
                      const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator.adaptive(strokeWidth: 2))),
                    for (final m in catalog?.models ?? const <Map<String, dynamic>>[])
                      modelRow(
                        m['value'] as String,
                        '${m['label'] ?? m['name'] ?? m['value']}',
                        detail: m['description'] is String ? m['description'] as String : null,
                      ),
                  ],
                ),
                if ((catalog?.efforts ?? const []).isNotEmpty)
                  AppListSection(
                    header: context.tr('Effort'),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final e in [null, ...catalog!.efforts])
                              ChoiceChip(
                                key: ValueKey('effort-option-${e ?? 'default'}'),
                                label: AppText(e == null ? 'Provider default' : effortLabel(e)),
                                selected: _effort == e,
                                showCheckmark: false,
                                onSelected: (_) {
                                  HapticFeedback.selectionClick();
                                  setState(() => _effort = e);
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
