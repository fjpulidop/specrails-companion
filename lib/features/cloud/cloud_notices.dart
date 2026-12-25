import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device.dart';
import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_door.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/cloud/cloud_senders.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/common.dart';
import '../../widgets/splash_mark.dart';
import '../specs/spec_ui.dart' show SpecButton;
import 'cloud_notice.dart';
import 'cloud_settings.dart' show CloudComputerScreen;
import 'cloud_words.dart';

/// Whether the app runs in a tab of a browser on Android, where the permission does not last.
final inAndroidTabProvider = Provider<bool>((ref) => appPlatform == TargetPlatform.android && !isInstalledWebApp);

/// The notices that reach this phone with the app closed: first what they are
/// and turning them on, and only then what can be decided about them.
class CloudNoticesScreen extends ConsumerStatefulWidget {
  const CloudNoticesScreen({super.key});
  @override
  ConsumerState<CloudNoticesScreen> createState() => _CloudNoticesScreenState();
}

class _CloudNoticesScreenState extends ConsumerState<CloudNoticesScreen> {
  /// What is being changed, by the key of its control. One thing at a time.
  String? _doing;

  /// How the last change went, when it is something that the state does not say, and which control asked for it.
  ({String control, String how})? _went;

  /// By computer, what came of asking it for a test, until it says how that one went.
  final _tests = <String, String>{};

  /// One that could tell this phone something was removed. It is said once, for as long as this screen is there.
  bool _isRemoved = false;

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    ref.listenManual(removedSenderProvider, fireImmediately: true, (_, isRemoved) {
      if (!isRemoved) return;
      setState(() => _isRemoved = true);
      ref.read(removedSenderProvider.notifier).told().ignore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  CloudController get _cloud => ref.read(cloudProvider.notifier);

  /// [ask] is called at once, inside the tap: a browser asks for its permission only there.
  Future<void> _do(String control, Future<String> Function() ask, {String? test}) async {
    if (_doing != null) return;
    final asked = ask();
    setState(() {
      _doing = control;
      _went = null;
      _tests.remove(test);
    });
    final how = await asked;
    if (!mounted) return;
    setState(() {
      _doing = null;
      if (test != null) {
        _tests[test] = how;
      } else if (how == 'dismissed' || how == 'failed') {
        _went = (control: control, how: how);
      }
    });
  }

  void _turn(bool on) => _do(on ? 'on' : 'off', () => _cloud.setNotices(on: on));

  bool get _isTurning => _doing == 'on' || _doing == 'off';

  /// Beside what was tapped, where the person is looking.
  Widget? _wentNote(List<String> controls) => switch (_went) {
    (:final control, :final how) when controls.contains(control) => _framed(
      Semantics(
        liveRegion: true,
        child: CloudNote(
          key: const ValueKey('notices-went'),
          icon: Icons.info_outline,
          text: how == 'dismissed' ? 'Your phone asked and got no answer. Turn them on again whenever you want.' : 'It did not work. Try again in a moment.',
        ),
      ),
      top: 0,
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final notices = ref.watch(cloudProvider.select((view) => view.state.notices));
    // On and off are two screens: each one is seen from its beginning.
    ref.listen(cloudProvider.select((view) => view.state.notices?.on), (_, _) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    ref.listen(cloudProvider.select((view) => view.state.notices), (_, notices) {
      for (final one in notices?.computers ?? const <NoticeComputer>[]) {
        if (one.last?.test == true) _tests.remove(one.id);
      }
    });
    // A notice leads here, and by then the phone may be out of the account.
    final (isOut, error) = ref.watch(cloudProvider.select((view) => (!view.state.signedIn, view.error)));
    return Scaffold(
      appBar: AppNavBar(floating: true, title: AppText('Notices')),
      body: ReadableWidth(
        maxWidth: 560,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.only(top: 8, bottom: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isOut)
                _framed(CloudNote(key: const ValueKey('notices-out'), icon: Icons.info_outline, text: cloudErrorText(context, error: error ?? 'signed_out')!))
              // Not known yet: the settings do not lead here then.
              else if (notices == null)
                const Padding(padding: EdgeInsets.all(24), child: EmptyState(icon: Icons.notifications_none, message: 'There is no information about notices right now. Look again in a moment.'))
              else if (notices.on)
                ..._on(context, notices)
              else
                ..._off(context, notices),
              if (notices != null) _WhoSees(),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _framed(Widget child, {double top = 16}) => Padding(padding: EdgeInsets.fromLTRB(16, top, 16, 0), child: child);

  /// Why there can be none here, and what to do about it. Null: there can.
  Widget? _cannot(CloudNotices notices) => switch (notices.can) {
    'install' => const CloudNote(
      key: ValueKey('notices-install'),
      icon: Icons.add_to_home_screen_rounded,
      text: 'On an iPhone or an iPad, notices only reach what is on the Home Screen. Open Specrails from there.',
      actions: [_More('Add Specrails to your Home Screen — tap Share, then “Add to Home Screen”.')],
    ),
    'blocked' => const CloudNote(
      key: ValueKey('notices-blocked'),
      icon: Icons.notifications_off_outlined,
      text: 'This phone does not let Specrails show notices. Allow them in its settings, among the notifications of Specrails or of your browser, and come back here.',
    ),
    'unsupported' => const CloudNote(
      key: ValueKey('notices-unsupported'),
      icon: Icons.notifications_off_outlined,
      text: 'This browser cannot receive notices. On Android, use Chrome or Firefox. On an iPhone, iOS 16.4 or later is needed.',
    ),
    'server' => const CloudNote(
      key: ValueKey('notices-server'),
      icon: Icons.hourglass_empty,
      text: 'Specrails Cloud has no notices yet. You do not have to do anything: they can be turned on here as soon as it has them.',
    ),
    _ => null,
  };

  List<Widget> _notes(BuildContext context, CloudNotices notices) {
    Widget again(String text, String action, {required bool on, required String key}) => CloudNote(
      key: ValueKey('notices-$key'),
      icon: Icons.error_outline,
      text: text,
      actions: [TextButton(key: ValueKey('notices-$key-again'), onPressed: _doing != null ? null : () => _turn(on), child: AppText(action))],
    );
    return [
      if (_cannot(notices) case final cannot?)
        _framed(cannot)
      else if (notices.problem == 'permission')
        _framed(again('This phone no longer lets Specrails show notices.', 'Allow them again', on: true, key: 'permission'))
      else if (notices.problem == 'failed')
        _framed(again(notices.on ? 'The notices could not be made ready on this phone.' : 'The notices could not be turned off completely on this phone.', 'Try again', on: notices.on, key: 'failed')),
      if (notices.problem == 'not_told')
        _framed(const CloudNote(key: ValueKey('notices-not-told'), icon: Icons.cloud_off_outlined, text: 'Specrails Cloud does not have your last change yet. It is sent again by itself.')),
      if (ref.watch(inAndroidTabProvider) && notices.can == 'yes')
        _framed(
          const CloudNote(
            key: ValueKey('notices-android'),
            icon: Icons.install_mobile_outlined,
            text: 'It is better to install Specrails: Chrome takes this permission away from a page that is rarely opened.',
            actions: [_More('Install Specrails — open your browser menu, then “Add to Home Screen”.')],
          ),
        ),
    ];
  }

  // ── Before ──
  List<Widget> _off(BuildContext context, CloudNotices notices) {
    final c = context.colors, toCompare = ref.watch(cloudProvider.select((view) => view.state)).toCompare;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: AppText('Know when an agent needs you', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, height: 1.25, fontWeight: FontWeight.w600, color: c.textPrimary)),
            ),
            const SizedBox(height: 10),
            AppText(
              'Your computers tell this phone when an agent waits for you, when it answers what you wrote from here, and when a Spec stops or one built alone is ready. Even with Companion closed.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.4, color: c.textMuted),
            ),
            const SizedBox(height: 24),
            _Look(notices.plain),
          ],
        ),
      ),
      ..._notes(context, notices),
      if (notices.can == 'yes' && notices.computers.isEmpty)
        _framed(
          CloudNote(
            key: const ValueKey('notices-compare'),
            icon: Icons.compare_arrows,
            text: 'Only a computer whose letters you have compared with this phone may send them.',
            actions: [
              for (final computer in toCompare)
                TextButton(
                  key: ValueKey('notices-compare-${computer.id}'),
                  onPressed: () => pushScreen(context, (_) => CloudComputerScreen(id: computer.id)),
                  child: Text('${context.tr('Compare the letters')} · ${computerName(context, computer)}', textAlign: TextAlign.center),
                ),
            ],
          ),
        )
      else if (notices.can == 'yes')
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                key: const ValueKey('notices-on'),
                onPressed: _doing != null ? null : () => _turn(true),
                child: _isTurning ? const _Doing() : AppText('Turn on notices', textAlign: TextAlign.center),
              ),
              const SizedBox(height: 10),
              AppText('Your phone will ask you whether to allow them.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted)),
            ],
          ),
        ),
      if (_wentNote(['on', 'off']) case final note?) Padding(padding: const EdgeInsets.only(top: 16), child: note),
      const SizedBox(height: 16),
    ];
  }

  // ── After ──
  List<Widget> _on(BuildContext context, CloudNotices notices) {
    final c = context.colors, apple = isApple(context), until = notices.until, toCompare = ref.watch(cloudProvider.select((view) => view.state)).toCompare;
    return [
      if (_isRemoved)
        _framed(
          Semantics(
            liveRegion: true,
            child: const CloudNote(key: ValueKey('notices-removed'), icon: Icons.check_circle_outline, text: 'Done: the computer that was removed can no longer tell this phone anything.'),
          ),
        ),
      ..._notes(context, notices),
      if (_wentNote(['on']) case final note?) Padding(padding: const EdgeInsets.only(top: 16), child: note),
      AppListSection(
        header: context.tr('What they say'),
        footer: context.tr('With names, whoever holds this phone can read them, even with the screen locked.'),
        children: [
          _choice(context, names: false, text: notices.plain, chosen: !notices.names),
          _choice(context, names: true, text: notices.named, chosen: notices.names),
        ],
      ),
      ?_wentNote(['plain', 'names']),
      AppListSection(
        header: context.tr('Who sends them'),
        footer: context.tr('Only a computer whose letters you have compared with this phone may send them. When one is removed, it leaves this list and can send nothing more to this phone. If it stays, turn off its notices here.'),
        children: [
          for (final computer in notices.computers) _computer(context, computer),
          for (final computer in toCompare)
            AppListTile(
              key: ValueKey('notices-compare-${computer.id}'),
              title: Text(computerName(context, computer), maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: AppText('It sends nothing until you compare the letters.'),
              onTap: () => pushScreen(context, (_) => CloudComputerScreen(id: computer.id)),
            ),
        ],
      ),
      AppListSection(
        header: context.tr('When nothing arrives'),
        children: [
          const _Fact(Icons.power_off_outlined, 'A computer that is off, asleep or without Specrails open sends nothing.'),
          const _Fact(Icons.cloud_off_outlined, 'Nor does one that cannot reach Specrails Cloud, until it can again.'),
          const _Fact(Icons.folder_off_outlined, 'Nor does a project that is only on a computer, in Local.'),
          const _Fact(Icons.notifications_off_outlined, 'Nor does a project, from the computer where you have muted its notifications.'),
          const _Fact(Icons.chat_bubble_outline, 'A question that an agent writes in its own words, with no card to choose from, only rings if you had written to it from this phone.'),
          if (until != null) _Fact(Icons.event_outlined, 'If you do not open Companion before {day}, they stop coming.', _day(context, until.toLocal())),
        ],
      ),
      AppListSection(
        children: [
          AppListTile(
            key: const ValueKey('notices-off'),
            navigates: false,
            leading: Icon(apple ? CupertinoIcons.bell_slash : Icons.notifications_off_outlined, color: c.danger),
            title: AppText('Turn off notices', style: TextStyle(color: c.danger)),
            trailing: _isTurning ? const _Doing() : null,
            onTap: _doing != null ? null : () => _turn(false),
          ),
        ],
      ),
      ?_wentNote(['off']),
    ];
  }

  static String _day(BuildContext context, DateTime day) => MaterialLocalizations.of(context).formatMediumDate(day);

  /// As far from today as it is on its own clock: this phone's, or UTC when nothing else is known.
  static String _lastDay(BuildContext context, DateTime day) {
    final now = day.isUtc ? DateTime.now().toUtc() : DateTime.now(), ago = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
    return ago < 1 ? context.tr('today|notices') : ago == 1 ? context.tr('yesterday|notices') : _day(context, day);
  }

  Widget _choice(BuildContext context, {required bool names, required NoticeText text, required bool chosen}) {
    final c = context.colors, apple = isApple(context), key = names ? 'names' : 'plain';
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: InkWell(
        key: ValueKey('notices-$key'),
        onTap: chosen || _doing != null ? null : () => _do(key, () => _cloud.setNotices(names: names)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: 24,
                child: _doing == key
                    ? const _Doing()
                    : Icon(
                        chosen ? (apple ? CupertinoIcons.checkmark_circle_fill : Icons.radio_button_checked) : (apple ? CupertinoIcons.circle : Icons.radio_button_off),
                        size: 24,
                        color: chosen ? c.primary : c.textMuted,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppText(names ? 'With names' : 'Without names', style: TextStyle(fontSize: apple ? 17 : 16, color: c.textPrimary)),
                    const SizedBox(height: 10),
                    _Look(text),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One of them: whether it may, how it stands, what to do about it and how the last one went.
  Widget _computer(BuildContext context, NoticeComputer computer) {
    final c = context.colors, id = computer.id, isReady = computer.stands == 'ready', mayTest = computer.wanted && (isReady || computer.stands == 'waiting'), last = computer.last;
    // Asking for a test is one more change, which that computer has still to take.
    final day = last == null ? '' : _lastDay(context, last.day), test = _tests[id], isAsked = test == 'asked' && last?.test != true;
    final lines = [
      if (!computer.wanted)
        'It sends nothing to this phone.'
      else ...[
        ?switch (computer.stands) {
          'ready' => 'It is ready to send you notices.',
          'waiting' when isAsked => null,
          'waiting' => 'It does not have your last change yet. It gets it as soon as Specrails is open there.',
          'old' => 'Its Specrails has no notices yet. Update it there.',
          'not_compared' => 'The letters of this phone are still to be compared there too, in Settings > Profiles.',
          'off' => 'They are turned off there, in Settings > Profiles.',
          _ => null,
        },
        if (isReady && last != null)
          switch (last.how) {
            'taken' when last.test => 'Your test was sent. If you did not see it, check whether this phone is silencing notices.',
            'taken' => 'The last one was sent: {day}.',
            'unreachable' => 'The last one could not be sent, for lack of connection: {day}.',
            'no_pass' => 'The last one could not be sent, because this phone had left no permission for that day: {day}. Opening Companion renews it.',
            _ => 'The last one was not accepted for this phone: {day}. This sorts itself out.',
          },
        if (!computer.accepts && mayTest) 'It does not accept orders from this phone. Turn it on there, in Settings > Profiles: “Accept orders from”.',
      ],
    ];
    // What came of what was tapped here: its switch, or a test.
    final came = _went?.control == id
        ? 'It did not work. Try again in a moment.'
        : last?.test == true
        ? null
        : switch (test) {
            null => null,
            'asked' => 'Requested. It comes in about a minute if that computer is on. Close Companion to see how it arrives.',
            'not_told' => 'Specrails Cloud could not be reached. Try again in a moment.',
            'off' => 'As it is now, that computer would not send it.',
            _ => 'It did not work. Try again in a moment.',
          };
    return Column(
      key: ValueKey('notices-computer-$id'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: AppListTile(
            navigates: false,
            title: Text(computer.name.isEmpty ? context.tr('Your computer') : computer.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final line in lines) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_onDay(context, line, day), style: const TextStyle(height: 1.35)))],
            ),
            trailing: _doing == id
                ? const SizedBox(width: 48, child: Center(child: _Doing()))
                : Switch.adaptive(
                    key: ValueKey('notices-wanted-$id'),
                    value: computer.wanted,
                    onChanged: _doing != null ? null : (wanted) => _do(id, () => _cloud.setNotices(computers: {id: wanted})),
                  ),
          ),
        ),
        if (mayTest || came != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (mayTest)
                  SpecButton(
                    context.tr('Send me a test'),
                    key: ValueKey('notices-test-$id'),
                    busy: _doing == 'test-$id',
                    onPressed: _doing != null ? null : () => _do('test-$id', () => _cloud.testNotices(id), test: id),
                  ),
                if (came != null)
                  Padding(
                    padding: EdgeInsets.only(top: mayTest ? 8 : 0),
                    child: Semantics(liveRegion: true, child: AppText(came, key: ValueKey('notices-came-$id'), style: TextStyle(fontSize: 13, height: 1.35, color: c.textMuted))),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// What each one on the way of a notice sees of it.
class _WhoSees extends StatelessWidget {
  @override
  Widget build(BuildContext context) => AppListSection(
    header: context.tr('Who sees what'),
    children: const [
      _Fact(Icons.lock_outline, 'On its way, nobody can read what a notice says.'),
      _Fact(
        Icons.cell_tower,
        'The company that delivers them to this phone (Apple, Google or Mozilla) sees that they come from Specrails, the internet address of your computer, when it sends, to which phone, and which ones are about the same thing.',
      ),
      _Fact(Icons.cloud_outlined, 'Specrails Cloud sees which of your computers may send them to this phone and when this phone renews that. Not what they say, nor whether they have names.'),
      _Fact(Icons.smartphone, 'Whoever holds this phone can read them, even with the screen locked.'),
    ],
  );
}

/// A short date ends in a full stop in some languages, and so does the sentence that has it.
String _onDay(BuildContext context, String text, String day) => context.trf(text, {'day': day}).replaceFirst('..', '.');

class _Fact extends StatelessWidget {
  final IconData icon;
  final String text, day;
  const _Fact(this.icon, this.text, [this.day = '']);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: c.textMuted),
          const SizedBox(width: 14),
          Expanded(child: Text(_onDay(context, text, day), style: TextStyle(fontSize: 15, height: 1.4, color: c.textPrimary))),
        ],
      ),
    );
  }
}

/// The second sentence of a note: how it is done.
class _More extends StatelessWidget {
  final String text;
  const _More(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 30, top: 8),
    child: AppText(text, style: TextStyle(fontSize: 14, height: 1.35, color: context.colors.textPrimary)),
  );
}

class _Doing extends StatelessWidget {
  const _Doing();
  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));
}

/// A notice as a phone shows it.
class _Look extends StatelessWidget {
  final NoticeText text;
  const _Look(this.text);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.surfaceAlt, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.border, width: 0.5)),
        child: Row(
          children: [
            // As its icon on the phone, whatever the theme.
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: const Color(0xFF1A1A1A), borderRadius: BorderRadius.circular(9)),
              alignment: Alignment.center,
              child: const SplashMark(width: 26, animate: false, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text.title, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: c.textPrimary)),
                  const SizedBox(height: 2),
                  Text(text.body, style: TextStyle(fontSize: 14, height: 1.3, color: c.textMuted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
