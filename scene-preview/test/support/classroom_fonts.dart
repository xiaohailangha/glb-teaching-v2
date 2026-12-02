import 'package:flutter/services.dart';

Future<void> loadTrialFonts() async {
  for (final f in {'NotoSansSC': 'assets/fonts/NotoSansSC-ui.ttf', 'NotoSansIPA': 'assets/fonts/NotoSans-IPA.ttf'}.entries) {
    await (FontLoader(f.key)..addFont(rootBundle.load(f.value))).load();
  }
}
