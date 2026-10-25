import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'site_preferences.dart';
import 'translations.dart';

const languageKey = 'specrails-web:language';
const languageNames = {
  'en': 'English',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'pt': 'Português',
  'it': 'Italiano',
  'zh': '中文',
  'ja': '日本語',
};
String resolveLanguage(String? saved, Iterable<Locale> browser) {
  if (languageNames.containsKey(saved)) return saved!;
  for (final locale in browser) {
    if (languageNames.containsKey(locale.languageCode)) {
      return locale.languageCode;
    }
  }
  return 'en';
}

final initialLanguageProvider = Provider<String>((ref) => 'en');
final languageProvider = NotifierProvider<LanguagePreference, String>(
  LanguagePreference.new,
);

class LanguagePreference extends Notifier<String> {
  @override
  String build() => ref.read(initialLanguageProvider);
  void sync(String value) {
    state = value;
  }

  Future<void> set(String value) async {
    if (!languageNames.containsKey(value)) return;
    state = value;
    try {
      await writeSitePreference(languageKey, value);
    } catch (_) {}
  }
}

extension CompanionTranslation on BuildContext {
  String tr(String key) =>
      translations[Localizations.localeOf(this).languageCode]?[key] ?? key;

  /// Translates [key] and fills its `{name}` placeholders from [args], so
  /// each locale can order the interpolated values naturally.
  String trf(String key, Map<String, Object?> args) {
    var out = tr(key);
    args.forEach((name, value) => out = out.replaceAll('{$name}', '$value'));
    return out;
  }
}

// Only explicitly marked interface copy passes through this widget.
class AppText extends StatelessWidget {
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  const AppText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });
  @override
  Widget build(BuildContext context) => Text(
    context.tr(data),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
    softWrap: softWrap,
  );
}

class LanguagePicker extends ConsumerWidget {
  const LanguagePicker({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    tooltip: context.tr('Language'),
    icon: const Icon(Icons.translate),
    initialValue: ref.watch(languageProvider),
    onSelected: (value) => ref.read(languageProvider.notifier).set(value),
    itemBuilder: (_) => languageNames.entries
        .map(
          (entry) => CheckedPopupMenuItem<String>(
            value: entry.key,
            checked: entry.key == ref.read(languageProvider),
            child: Text(entry.value),
          ),
        )
        .toList(),
  );
}
