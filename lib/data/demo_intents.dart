/// The sample project's Intents as Desktop answers them (`options.op: "state"`):
/// one that is ready, one that asks something only the person can decide, one
/// that Auto Check is reading, and a small change.
const demoIntents = <Map<String, Object?>>[
  {
    'ref': 'spec:demo/14',
    'record': {
      'id': 14,
      'state': 'intent',
      'title': 'Rate-limit the password reset endpoint',
      'problem': 'Nothing stops someone from asking for a new password over and over, for any account.',
      'outcome': 'Whoever asks for a new password too many times in a row is told how long to wait.',
      'conversationId': 'demo-review',
      'criteria': [
        {'id': 'C1', 'text': 'The sixth request within 15 minutes is turned away, with a message that says how long to wait.', 'shown': 'npm test -- password-reset', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
        {'id': 'C2', 'text': 'Each request that is turned away leaves a line in the security log, with the time.', 'shown': 'npm test -- security-log', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
        {'id': 'C3', 'text': 'The message they read is clear and kind.', 'shown': 'You read it on the reset page', 'kind': 'judgement', 'accepted': false, 'proposedBy': 'agent'},
      ],
      'constraints': ['No new dependency.'],
      'outOfScope': ['The sign-in page, which has its own limit.'],
      'openQuestions': [
        {
          'question': 'Does the limit apply to each account, or to each address people connect from?',
          'changes': 'Everybody in an office shares one address: five colleagues would use it up together.',
          'options': [
            {
              'text': 'For each account',
              'recommended': true,
              'criteria': [
                {'text': 'Two people on the same network do not use up each other’s tries.', 'shown': 'npm test -- password-reset', 'kind': 'checkable'},
              ],
            },
            {'text': 'For each address'},
          ],
        },
      ],
      'decisions': [
        {
          'id': 'D1',
          'text': 'Five requests every 15 minutes.',
          'reason': 'It is what the sign-in page allows today.',
          'by': 'agent',
          'defining': true,
          'otherwise': {'text': 'Three requests an hour', 'careful': 'Somebody who mistypes their email twice would be left waiting.'},
        },
        {'id': 'D2', 'text': 'Whoever is turned away sees the same page, with the message above the form.', 'reason': '', 'by': 'agent', 'defining': true},
      ],
      'marks': [
        {
          'id': 'M1',
          'about': 'criterion',
          'criterionId': 'C2',
          'text': 'It does not say where one would look to see it.',
          'state': 'resolved',
          'settled': {'by': 'agent', 'text': 'It goes to the security log, where the sign-in page writes too.', 'where': 'src/lib/security-log.ts'},
        },
      ],
      'found': {
        'places': [
          {'path': 'src/auth/reset.ts', 'symbol': 'requestReset', 'why': 'Every request for a new password comes in here.'},
          {'path': 'src/auth/sign-in.ts', 'symbol': 'signIn', 'why': 'It already has a limit, and this one can work the same way.'},
        ],
        'today': 'Each request sends an email, however many there are.',
        'reuse': ['src/lib/rate-limit.ts, which the sign-in page uses'],
        'commands': ['npm test -- auth'],
        'discarded': ['A puzzle to solve before asking: it gets in the way of everybody.'],
      },
      'seeing': 'Ask for a new password six times in a row. The sixth tells you to wait.',
      'reading': {'state': 'done'},
      'readerSeen': {'body': 'demo', 'criteria': {}},
    },
    'summary': {
      'id': 14,
      'ref': 'spec:demo/14',
      'state': 'intent',
      'conversationId': 'demo-review',
      'title': 'Rate-limit the password reset endpoint',
      'criteria': {'total': 3, 'accepted': 0, 'proven': 0, 'judgement': 1},
      'decisions': 2,
      'amendments': {'applied': 0, 'pending': 0},
      'marks': 0,
      'findings': {'open': 0, 'blocking': 0},
      'intent': {'stage': 'ready', 'asks': 1, 'small': false, 'looked': true, 'version': 'demo-14'},
    },
    'rules': demoRules,
    'gaps': [],
    'supervisor': {'log': []},
    'delivering': false,
  },
  {
    'ref': 'spec:demo/16',
    'record': {
      'id': 16,
      'state': 'intent',
      'title': 'Add Apple Pay to the checkout flow',
      'problem': 'On a phone, typing the card number is where most people leave.',
      'outcome': 'Whoever has Apple Pay on their phone pays with one tap, without typing a card number.',
      'criteria': [
        {'id': 'C1', 'text': 'The payment step shows the Apple Pay button on the phones that have it.', 'shown': 'npm test -- payment-step', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
        {'id': 'C2', 'text': 'On the rest, the payment step stays as it is.', 'shown': 'npm test -- payment-step', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
        {'id': 'C3', 'text': 'The button is the first thing one sees in the step.', 'shown': 'You look at it on your phone', 'kind': 'judgement', 'accepted': false, 'proposedBy': 'agent'},
      ],
      'outOfScope': ['The payment step of the website on a computer.'],
      'openQuestions': [
        {
          'question': 'Which address does the order go to?',
          'changes': 'Somebody who has moved may still have the old one in Apple Pay.',
          'options': [
            {
              'text': 'The one they typed in the shop, as today',
              'criteria': [
                {'text': 'The order goes to the address typed in the shop, whatever Apple Pay says.', 'shown': 'npm test -- payment-step', 'kind': 'checkable'},
              ],
            },
            {
              'text': 'The one Apple Pay gives, already filled in',
              'criteria': [
                {'text': 'Whoever pays with Apple Pay does not type an address.', 'shown': 'npm test -- payment-step', 'kind': 'checkable'},
              ],
              'careful': 'An address outside the delivery areas would only be found out once the order is paid.',
            },
          ],
        },
      ],
      'decisions': [
        {
          'id': 'D1',
          'text': 'It is tried with test cards until you say otherwise.',
          'reason': 'That way nobody is charged while it is being built.',
          'by': 'agent',
          'defining': true,
        },
      ],
      'found': {
        'places': [
          {'path': 'src/checkout/payment-step.tsx', 'symbol': 'PaymentStep', 'why': 'The button goes here, above the card form.'},
        ],
        'today': 'The step has one form, for the card.',
        'reuse': ['src/checkout/payment.ts, which already charges with a token'],
        'commands': ['npm test -- checkout'],
      },
      'seeing': 'Open the checkout on your phone and pay with the button at the top.',
      'sketch': {'hash': 'demo-sketch', 'note': 'The payment step, with the button above the card'},
      'careful': ['It charges people money: whoever buys pays for a mistake here.'],
      'reading': {'state': 'done'},
      'readerSeen': {'body': 'demo', 'criteria': {}},
    },
    'summary': {
      'id': 16,
      'ref': 'spec:demo/16',
      'state': 'intent',
      'title': 'Add Apple Pay to the checkout flow',
      'criteria': {'total': 3, 'accepted': 0, 'proven': 0, 'judgement': 1},
      'decisions': 1,
      'amendments': {'applied': 0, 'pending': 0},
      'marks': 0,
      'findings': {'open': 0, 'blocking': 0},
      'intent': {'stage': 'asks', 'asks': 1, 'small': false, 'looked': true, 'version': 'demo-16'},
    },
    'rules': demoRules,
    'gaps': [],
    'supervisor': {'log': []},
    'delivering': false,
  },
  {
    'ref': 'spec:demo/17',
    'record': {
      'id': 17,
      'state': 'intent',
      'title': 'Search: typo tolerance for product names',
      'problem': 'One wrong letter and the search says there is nothing.',
      'outcome': 'Whoever types “snekers” still finds the sneakers.',
      'criteria': [
        {'id': 'C1', 'text': 'Up to two wrong letters in a word still find the product.', 'shown': 'npm test -- search', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
        {'id': 'C2', 'text': 'What is spelled right comes first.', 'shown': 'npm test -- search', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
      ],
      'decisions': [
        {'id': 'D1', 'text': 'Words of three letters or fewer have to be spelled right.', 'reason': 'With so few letters nearly anything would match.', 'by': 'agent', 'defining': true},
      ],
      'found': {
        'places': [
          {'path': 'src/search/products.ts', 'symbol': 'searchProducts', 'why': 'It compares the names letter by letter.'},
        ],
        'commands': ['npm test -- search'],
      },
      'seeing': 'Type “snekers” in the search box.',
      'reading': {'state': 'reading'},
    },
    'summary': {
      'id': 17,
      'ref': 'spec:demo/17',
      'state': 'intent',
      'title': 'Search: typo tolerance for product names',
      'criteria': {'total': 2, 'accepted': 0, 'proven': 0, 'judgement': 0},
      'decisions': 1,
      'amendments': {'applied': 0, 'pending': 0},
      'marks': 0,
      'findings': {'open': 0, 'blocking': 0},
      'intent': {'stage': 'checking', 'asks': 0, 'small': false, 'looked': true, 'version': 'demo-17'},
    },
    'rules': demoRules,
    'gaps': [],
    'supervisor': {'log': []},
    'delivering': false,
  },
  {
    'ref': 'spec:demo/20',
    'record': {
      'id': 20,
      'state': 'intent',
      'title': 'Prices in the cart with two decimals',
      'problem': 'The cart shows 12.5 where the rest of the shop shows 12.50.',
      'outcome': 'The cart shows 12.50, as the rest of the shop does.',
      'criteria': [
        {'id': 'C1', 'text': 'Every price in the cart has two decimals.', 'shown': 'npm test -- cart-price', 'kind': 'checkable', 'accepted': false, 'proposedBy': 'agent'},
      ],
      'found': {
        'places': [
          {'path': 'src/cart/line.tsx', 'symbol': 'CartLine', 'why': 'It formats the price on its own.'},
        ],
        'reuse': ['src/lib/money.ts, which the rest of the shop uses'],
        'commands': ['npm test -- cart'],
      },
      'small': {'on': true, 'by': 'agent'},
      'reading': {'state': 'done'},
      'readerSeen': {'body': 'demo', 'criteria': {}},
    },
    'summary': {
      'id': 20,
      'ref': 'spec:demo/20',
      'state': 'intent',
      'title': 'Prices in the cart with two decimals',
      'criteria': {'total': 1, 'accepted': 0, 'proven': 0, 'judgement': 0},
      'decisions': 0,
      'amendments': {'applied': 0, 'pending': 0},
      'marks': 0,
      'findings': {'open': 0, 'blocking': 0},
      'intent': {'stage': 'ready', 'asks': 0, 'small': true, 'looked': true, 'version': 'demo-20'},
    },
    'rules': demoRules,
    'gaps': [],
    'supervisor': {'log': []},
    'delivering': false,
  },
];

/// The rules a build of the sample project starts with.
const demoRules = <String, Object?>{
  'machine': {'strict': true, 'allow': []},
  'keepTheBar': true,
  'budget': {'minutes': 240, 'spendUsd': null},
  'personOnly': {'provided': []},
  'noProgress': {'warnAt': 3, 'stopAt': 6},
  'specrailsFailure': {'retries': 1},
};

/// The sketch of the one that has one (`options.op: "sketch"`).
const demoSketch = '''
<!doctype html><meta charset="utf-8"><style>
body{margin:0;background:#f4f4f2;font:16px/1.4 system-ui,sans-serif;color:#1d1d1b;display:grid;place-items:center;min-height:100vh}
main{width:320px;background:#fff;border:1px solid #ddd;border-radius:16px;padding:20px}
h1{font-size:18px;margin:0 0 14px}
b{display:block;background:#000;color:#fff;border-radius:10px;padding:13px;text-align:center}
i{display:block;margin:14px 0;text-align:center;color:#777;font-style:normal}
p{margin:0 0 10px;border:1px solid #ccc;border-radius:10px;padding:11px;color:#777}
</style><main><h1>Payment</h1><b>Pay with Apple Pay</b><i>or with a card</i><p>Card number</p><p>Month and year</p></main>
''';
