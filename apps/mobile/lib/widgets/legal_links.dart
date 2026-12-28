import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/constants.dart';
import '../core/theme.dart';

Future<void> openSitePage(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView)
      .catchError((Object _) => false);
  if (!opened) {
    messenger.showSnackBar(SnackBar(content: Text('We couldn’t open $url')));
  }
}

/// What someone agrees to by creating an account or signing in.
class TermsNotice extends StatelessWidget {
  const TermsNotice({super.key, required this.action});

  /// For example "creating an account".
  final String action;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 13, color: AppColors.textSecondary);
    return Column(
      children: [
        Text(
          'By $action you agree to our terms. Bullying, hate and sexual content are not allowed.',
          textAlign: TextAlign.center,
          style: style,
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: () => openSitePage(context, termsUrl),
              child: const Text('Terms'),
            ),
            TextButton(
              onPressed: () => openSitePage(context, privacyUrl),
              child: const Text('Privacy'),
            ),
          ],
        ),
      ],
    );
  }
}
