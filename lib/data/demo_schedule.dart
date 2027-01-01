/// The night of the sample project, as a Desktop tells it to the phone (`specrails_specs(schedule)`).
library;

const _project = {'id': 'demo-project', 'name': 'acme-storefront'};

DateTime _tonight(DateTime now) {
  final at = DateTime(now.year, now.month, now.day, 23, 30);
  return at.isAfter(now) ? at : at.add(const Duration(days: 1));
}

Map<String, Object?> _start(String at, String label, [Map<String, Object?> more = const {}]) => {'at': at, 'label': label, 'until': '07:00', 'untilLabel': '7:00 AM', 'keepFree': 20, 'spendUsd': null, ...more};
Map<String, Object?> _offer(String id, String label, Map<String, Object?> args) => {
  'id': id,
  'label': label,
  'tier': 'write',
  'call': {'tool': 'specrails_specs', 'args': {'action': 'schedule', ...args}},
};

/// What starts tonight, and how last night went.
Map<String, Object?> demoSchedule(DateTime now) {
  final startsAt = _tonight(now).toUtc(), isNear = startsAt.difference(now).inHours < 12;
  return {
    'at': now.toUtc().toIso8601String(),
    'lists': [
      {
        'ref': 'schedule:demo',
        'title': 'Tonight, 11:30 PM',
        'moment': 'ahead',
        'aside': isNear ? 'soon' : '',
        'counts': '1 Spec',
        'where': 'Nothing starts after 7:00 AM · leaves 20% of your plan free',
        'startsAt': startsAt.toIso8601String(),
        'start': _start(startsAt.toIso8601String(), 'Tonight, 11:30 PM'),
        'rows': [
          {
            'ref': 'spec:demo/23',
            'title': 'Show delivery times in the cart',
            'project': _project,
            'mark': 'queued',
            'line': 'acme-storefront',
            'specs': [
              {'id': 23, 'title': 'Show delivery times in the cart'},
            ],
            'state': {
              'offers': [
                _offer('now', 'Launch now', {'refs': ['spec:demo/23'], 'options': {'op': 'now'}}),
                _offer('remove', 'Take it off the list', {'refs': ['spec:demo/23'], 'options': {'op': 'remove'}}),
              ],
            },
          },
        ],
        'state': {
          'offers': [
            _offer('now', 'Launch now', {'ref': 'schedule:demo', 'options': {'op': 'now'}}),
            _offer('remove', 'Remove them all', {'ref': 'schedule:demo', 'options': {'op': 'remove'}}),
          ],
        },
      },
    ],
    'last': {
      'title': 'Last night',
      'aside': '1 delivered',
      'rows': [
        {
          'ref': 'chain:demo/K2',
          'title': 'Milestone 1',
          'project': _project,
          'mark': 'done',
          'line': 'acme-storefront · merged',
          'specs': [
            {'id': 3, 'title': 'Show the total in the cart'},
            {'id': 4, 'title': 'Remember the last address'},
          ],
          'pr': {'number': 12, 'url': 'https://github.com/example/shop/pull/12'},
        },
      ],
    },
  };
}

/// What can be given an hour in it.
Map<String, Object?> demoScheduleChoices(DateTime now) {
  String day(int ahead) => DateTime(now.year, now.month, now.day + ahead).toIso8601String().split('T').first;
  return {
    'today': day(0),
    'ready': [
      {'ref': 'spec:demo/19', 'title': 'Redesign the onboarding checklist', 'line': 'acme-storefront · goes on from where it stopped', 'count': 1, 'project': _project, 'specs': [19]},
    ],
    'notYet': [
      {'ref': 'spec:demo/16', 'title': 'Add Apple Pay to the checkout flow', 'line': 'Its Intent is not saved yet'},
      {'ref': 'chain:demo/K1', 'title': 'Milestone 2', 'line': 'It is being built'},
    ],
    'starts': [_start('tonight', 'Tonight, 11:30 PM', const {'ref': 'schedule:demo', 'aside': '1 Spec'}), _start('tomorrow', 'Tomorrow, 11:30 PM')],
    'days': [
      for (final (ahead, label) in const ['Today', 'Tomorrow', 'In 2 days', 'In 3 days', 'In 4 days', 'In 5 days', 'In 6 days'].indexed) {'day': day(ahead), 'label': label},
    ],
    'shares': [
      {'value': null, 'label': 'Nothing'},
      for (final share in const [10, 20, 30, 50]) {'value': share, 'label': '$share%', 'text': 'You now have 71% of Claude left this week.'},
    ],
    'awake': 'The computer has to be on and awake at that time.',
    'empty': '',
  };
}
