import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_order_providers.dart';
import '../../data/cloud/cloud_orders.dart';
import '../../data/mission_models.dart';
import '../../data/mission_repository.dart';
import '../../widgets/adaptive.dart';
import '../cloud/order_status.dart' show ComparePlace;
import '../cloud/order_words.dart';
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

/// Picks provider, model and effort from Desktop's catalog, in a small sheet:
/// the providers as a segmented control, model and effort as rows that open a
/// menu of their options. Returns the choice on Done, null when dismissed.
Future<ModelChoice?> showModelPicker(
  BuildContext context, {
  required MissionRepository repository,
  /// The ones of the project: with [places], each computer has its own.
  required List<String> providers,
  required ModelChoice current,
  /// The computers of the person where the mission can be, the one where it is, and what to do with the one they choose.
  List<OrderPlace> places = const [],
  String? project,
  String? computer,
  ValueChanged<String>? onComputer,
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
      places: places,
      project: project,
      computer: computer,
      onComputer: onComputer,
    ),
  );
}

class _ModelPicker extends StatefulWidget {
  final MissionRepository repository;
  final List<String> providers;
  final ModelChoice current;
  final List<OrderPlace> places;

  /// Whose places they are: the letters can be compared from here, and what each one takes follows it.
  final String? project;
  final String? computer;
  final ValueChanged<String>? onComputer;
  const _ModelPicker({required this.repository, required this.providers, required this.current, this.places = const [], this.project, this.computer, this.onComputer});
  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  late String? _computer = widget.computer;
  late String _provider = _providers.contains(widget.current.provider) ? widget.current.provider : _providers.first;
  // A model and effort belong to their provider.
  late String? _model = _provider == widget.current.provider ? widget.current.model : null;
  late String? _effort = _provider == widget.current.provider ? widget.current.effort : null;

  bool get _choosesComputer => widget.onComputer != null && widget.places.any((place) => place.id != widget.computer);

  /// Each computer has its own agents, and its own models.
  List<String> get _providers => agentsToOffer(widget.providers, widget.places.where((place) => place.id == _computer).firstOrNull);
  MissionRepository get _repository => widget.repository.on(_computer);

  void _pickComputer(String? id) {
    if (id == null || id == _computer) return;
    setState(() {
      _computer = id;
      _catalogs.clear();
      _modelEfforts.clear();
      _failed.clear();
      if (!_providers.contains(_provider)) {
        _provider = _providers.first;
        _model = _effort = null;
      }
    });
    _load(_provider);
    _loadEfforts(_provider, _model);
  }

  /// Each provider's catalog, read once per sheet.
  final _catalogs = <String, ({List<Map<String, dynamic>> models, List<String> efforts})>{};
  final _failed = <String>{};

  /// The efforts each chosen model takes (`provider|model`): Codex models
  /// differ (some go up to Ultra, some stop at Very high).
  final _modelEfforts = <String, List<String>>{};
  String _effortKey(String provider, String? model) => '$provider|${model ?? ''}';

  @override
  void initState() {
    super.initState();
    _load(_provider);
    _loadEfforts(_provider, _model);
  }

  Future<void> _loadEfforts(String provider, String? model) async {
    final key = _effortKey(provider, model), computer = _computer;
    if (model == null || _modelEfforts.containsKey(key)) return;
    try {
      final catalog = await _repository.models(provider, model: model);
      final efforts = [for (final e in (catalog['efforts'] is List ? catalog['efforts'] as List : const [])) '$e'];
      if (!mounted || computer != _computer) return;
      setState(() {
        _modelEfforts[key] = efforts;
        // An effort the new model does not take goes back to the default.
        if (_provider == provider && _model == model && _effort != null && !efforts.contains(_effort)) _effort = null;
      });
    } catch (_) {/* The provider's range stays. */}
  }

  Future<void> _load(String provider) async {
    if (_catalogs.containsKey(provider)) return;
    final computer = _computer;
    try {
      final catalog = await _repository.models(provider);
      final models = missionRows(catalog['models']).where((row) => row['value'] is String).toList();
      final efforts = [for (final e in (catalog['efforts'] is List ? catalog['efforts'] as List : const [])) '$e'];
      if (mounted && computer == _computer) {
        setState(() {
          _catalogs[provider] = (models: models, efforts: efforts);
          // That computer does not have the model that was chosen on another one.
          if (computer != widget.computer && _provider == provider && !models.any((row) => row['value'] == _model)) _model = _effort = null;
        });
      }
    } catch (_) {
      if (mounted && computer == _computer) setState(() => _failed.add(provider));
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
    _loadEfforts(provider, _model);
  }

  @override
  Widget build(BuildContext context) {
    final apple = isApple(context);
    final catalog = _catalogs[_provider];
    final failed = _failed.contains(_provider);
    final models = catalog?.models ?? const <Map<String, dynamic>>[];
    String modelLabelOf(Map<String, dynamic> m) => '${m['label'] ?? m['name'] ?? m['value']}';
    final efforts = _modelEfforts[_effortKey(_provider, _model)] ?? catalog?.efforts ?? const <String>[];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(child: AppText(_choosesComputer ? 'Computer and model' : 'Model', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4))),
                  TextButton(
                    key: const ValueKey('model-done'),
                    onPressed: () {
                      if (_computer case final chosen? when chosen != widget.computer) widget.onComputer?.call(chosen);
                      Navigator.pop(context, ModelChoice(_provider, model: _model, effort: _effort));
                    },
                    child: AppText('Done', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            if (_choosesComputer)
              Consumer(builder: (context, ref, _) {
                final live = widget.project == null ? null : ref.watch(missionPlacesProvider(widget.project!)).value;
                final places = live == null || live.isEmpty ? widget.places : live;
                return AppListSection(
                children: [
                  PullDownRow<String?>(
                    key: const ValueKey('computer-select'),
                    title: context.tr('Computer'),
                    value: _computer,
                    options: [
                      if (_computer == null) (value: null, label: context.tr('Choose'), detail: null),
                      for (final place in places) (value: place.id, label: orderComputer(context, place.name), detail: placeWhyWords(context, place) ?? placeSeenWords(context, place)),
                    ],
                    optionKey: (v) => 'computer-option-${v ?? 'none'}',
                    isEnabled: (v) => v == widget.computer || places.any((place) => place.id == v && place.why == null),
                    onChanged: _pickComputer,
                  ),
                  for (final place in places)
                    if (!place.compared) ComparePlace(place),
                ],
              );
              }),
            if (_providers.length > 1)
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
                            for (final p in _providers)
                              p: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(providerLabel(p), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                          },
                        )
                      : SegmentedButton<String>(
                          key: const ValueKey('model-provider'),
                          showSelectedIcon: false,
                          segments: [for (final p in _providers) ButtonSegment(value: p, label: Text(providerLabel(p)))],
                          selected: {_provider},
                          onSelectionChanged: (v) => _pickProvider(v.first),
                        ),
                ),
              ),
            // Two rows, each a pull-down of its options with the chosen one
            // checked: the sheet stays the same small size whatever the catalog.
            AppListSection(
              footer: failed ? context.tr('Models unavailable. Desktop will use the provider default.') : null,
              children: [
                PullDownRow<String?>(
                  key: const ValueKey('model-select'),
                  title: context.tr('Model'),
                  loading: catalog == null && !failed,
                  value: _model,
                  options: [
                    (value: null, label: context.tr('Provider default'), detail: null),
                    for (final m in models)
                      (value: m['value'] as String, label: modelLabelOf(m), detail: m['description'] is String ? m['description'] as String : null),
                  ],
                  optionKey: (v) => 'model-option-${v ?? 'default'}',
                  onChanged: (v) {
                    setState(() => _model = v);
                    _loadEfforts(_provider, v);
                  },
                ),
                // There while it is read too: the sheet does not move under the finger.
                if (efforts.isNotEmpty || (catalog == null && !failed))
                  PullDownRow<String?>(
                    key: const ValueKey('effort-select'),
                    title: context.tr('Effort'),
                    loading: efforts.isEmpty,
                    value: _effort,
                    options: [
                      (value: null, label: context.tr('Provider default'), detail: null),
                      for (final e in efforts) (value: e, label: context.tr(effortLabel(e)), detail: null),
                    ],
                    optionKey: (v) => 'effort-option-${v ?? 'default'}',
                    onChanged: (v) => setState(() => _effort = v),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One setting as a row — its name on the left, the chosen option and an
/// up/down chevron on the right — that opens a menu of the options with the
/// chosen one checked (the iOS pull-down pattern; a dropdown on Android).
class PullDownRow<T> extends StatelessWidget {
  final String title;
  final T value;
  final List<({T value, String label, String? detail})> options;
  final String Function(T value) optionKey;
  final ValueChanged<T> onChanged;
  final bool loading;

  /// Whether an option can be chosen; its detail says why not.
  final bool Function(T value)? isEnabled;
  const PullDownRow({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.optionKey,
    required this.onChanged,
    this.loading = false,
    this.isEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apple = isApple(context);
    final chosen = options.where((o) => o.value == value).firstOrNull ?? options.first;
    // The menu's right edge lines up with the row's, as an iOS pull-down
    // opens next to the value it changes; a fixed width makes that exact.
    const menuWidth = 260.0;
    return LayoutBuilder(builder: (context, box) => MenuAnchor(
      alignmentOffset: Offset(box.maxWidth - menuWidth - 8, 4),
      style: MenuStyle(
        elevation: const WidgetStatePropertyAll(8),
        backgroundColor: WidgetStatePropertyAll(c.surfaceAlt),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
        minimumSize: const WidgetStatePropertyAll(Size(menuWidth, 0)),
        maximumSize: WidgetStatePropertyAll(Size(menuWidth, MediaQuery.sizeOf(context).height * .6)),
      ),
      menuChildren: [
        for (final o in options)
          MenuItemButton(
            key: ValueKey(optionKey(o.value)),
            style: MenuItemButton.styleFrom(minimumSize: const Size(menuWidth, 44), padding: const EdgeInsets.symmetric(horizontal: 14)),
            leadingIcon: SizedBox(
              width: 20,
              child: o.value == value ? Icon(apple ? CupertinoIcons.checkmark_alt : Icons.check, size: 18, color: c.textPrimary) : null,
            ),
            onPressed: isEnabled?.call(o.value) == false
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onChanged(o.value);
                  },
            child: o.detail == null
                ? Text(o.label, style: TextStyle(fontSize: apple ? 17 : 16, color: c.textPrimary))
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(o.label, style: TextStyle(fontSize: apple ? 17 : 16, color: c.textPrimary)),
                      Text(o.detail!, maxLines: isEnabled?.call(o.value) == false ? 4 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.textMuted)),
                    ],
                  ),
          ),
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        label: '$title: ${chosen.label}',
        excludeSemantics: true,
        child: AppListTile(
          navigates: false,
          title: Text(title),
          trailing: loading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      // The title keeps its room, also where the row is narrow.
                      constraints: BoxConstraints(maxWidth: math.max(0, math.min(MediaQuery.sizeOf(context).width * .5, box.maxWidth - 140))),
                      child: Text(chosen.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: apple ? 17 : 16, color: c.textMuted)),
                    ),
                    const SizedBox(width: 4),
                    Icon(apple ? CupertinoIcons.chevron_up_chevron_down : Icons.unfold_more, size: 16, color: c.textMuted),
                  ],
                ),
          onTap: loading
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  menu.isOpen ? menu.close() : menu.open();
                },
        ),
      ),
    ));
  }
}
