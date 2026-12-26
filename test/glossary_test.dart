// A thing has one name in each language, the one Desktop gives it: whoever goes
// from one to the other reads of the same thing (there, the list is in
// client/src/lib/__tests__/glossary.test.ts).
import 'package:flutter_test/flutter_test.dart';
import 'package:specrails_companion/core/translations.dart';

RegExp _any(String pattern) => RegExp(pattern, caseSensitive: false);

/// A Spec has a capital, but in what one types (`@spec:`).
final _smallSpec = RegExp(r'(?<![@`/])\bspecs?\b(?![:`/])');

/// Names that something had, or that another app would give it.
final _anotherName = <String, List<RegExp>>{
  'en': [
    _smallSpec,
    _any(r'\b(composer|caps?|executions?|budgets?|jobs?|loops?|milestones?|pipelines?|tickets?|fresh reader)\b'),
    _any(r'\bintegrat\w+ locally\b'),
  ],
  'es': [
    _smallSpec,
    _any(r'\b(checkouts?|compositor|tel[eé]fonos?|sub-agentes?|dashboard|jobs?|tickets?|runs?|presupuestos?|especificaci[oó]n(es)?)\b|\braíl'),
    _any(r'\bintegr\w* en local\b'),
    _any(r'\b(el|un|del|al|este|ese|los|unos) specs?\b|\bspecs? (detenid[oa]s?|guardados?|entregados?|parados?)\b'),
  ],
  'fr': [
    _smallSpec,
    _any(r'\b(checkouts?|zone de saisie|budgets?|tickets?|jetons?)\b|\blimites? de dépenses\b|\bint[ée]gr\w+ (en local|localement)\b'),
    _any(r'\b(le|un|du|au|ce) spec\b|\bspecs? (arrêtés?|enregistrés?|livrés?)(?![e\w])'),
  ],
  'de': [
    RegExp(r'\b(Checkouts?|Handys?|Smartphones?|Repositories|Themes?|Turns?|Tickets?|Schienen?)\b|Integrations(zweig|branch)|\bPull-Requests?\b(?!-)|[Bb]udget'),
    _any(r'\blokal\w* integrier|zusammenführ|zusammengeführ'),
    RegExp(r'\b(das|ein|einen|dem|des) Specs?\b(?!-)'),
    // The person is "du", with a capital only where a sentence begins.
    RegExp(r'(?<=[a-zäöüß,] )(Du|Dir|Dich|Dein\w*)\b'),
  ],
  'pt': [
    _smallSpec,
    _any(r'\b(checkouts?|compositor|telefones?|ramos?|browsers?|sub-agentes?|achados?|or[çc]amentos?|trilhos?|tickets?)\b|\blimites? de gastos\b|\bintegr\w* localmente\b'),
    _any(r'\b(o|um|do|ao|no|pelo|os|dos|aos) specs?\b|\bspecs? (parados?|guardados?)\b'),
    // The person is addressed formally.
    _any(r'\b(tu|teu|tua|teus|tuas|queres|podes|tens)\b(?!/)'),
  ],
  'it': [
    _smallSpec,
    _any(r'\b(checkouts?|campo di scrittura|ram[oi]|bacheca|impegno|budget|binari|binario|tickets?)\b|\bsotto-agent|\bintegr\w* in locale\b'),
    // A Spec is feminine, and the same word for one and for several.
    _any(r'\b(il|lo|uno|del|dello|allo|al|gli|degli) spec\b|\bspec (fermato|salvato|consegnato|interrott[ae])\b|\bspecs\b'),
  ],
  'zh': [_smallSpec, RegExp(r'检出|回合|本地集成|预算|轨道|规格|提供方|智能体|工单|审核|\brails?\b')],
  'ja': [_smallSpec, RegExp('作業コピー|仕様|メッセージ欄|推論(の強[度さ]|レベル)|ローカル(に)?統合|予算|スペック|チケット|フォルダ(?!ー)'), _any('(?<![a-z])rails?(?![a-z])')],
};

/// What a sentence says besides what is put in it.
String _said(String text) => text.replaceAll(RegExp(r'\{\w+\}'), '');

void main() {
  for (final MapEntry(key: language, value: names) in _anotherName.entries) {
    test('$language: nothing goes back to a name that Desktop does not give it', () {
      expect([
        for (final MapEntry(:key, :value) in translations[language]!.entries)
          for (final name in names)
            if (name.firstMatch(_said(value)) case final found?) '"${found[0]}" in: $value   <$key>',
      ], isEmpty);
    });
  }

  test('Chinese and Japanese ask, separate and close with marks of their own', () {
    final narrow = RegExp(r'[぀-ヿ一-鿿}][?!,;:]|[぀-ヿ一-鿿] ?\(|\)[぀-ヿ一-鿿]');
    for (final language in ['zh', 'ja']) {
      expect([for (final text in translations[language]!.values) if (narrow.hasMatch(text)) text], isEmpty, reason: language);
    }
  });

  test('work that is being reviewed has one name in each language', () {
    for (final MapEntry(key: language, value: texts) in translations.entries) {
      if (language != 'en') expect(texts['On Review'], texts['In review'], reason: language);
    }
  });
}
