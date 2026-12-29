import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:familyline/core/theme.dart';

/// The app must look right the first time it opens, even with no internet.
void main() {
  testWidgets('every font the theme uses is inside the app', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);

    await tester.runAsync(() async {
      AppTheme.light;
      // Throws if a font would have to be downloaded.
      await GoogleFonts.pendingFonts();
    });
  });
}
