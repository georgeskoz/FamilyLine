import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/constants.dart';

Future<void> openSitePage(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView)
      .catchError((Object _) => false);
  if (!opened) {
    messenger.showSnackBar(SnackBar(content: Text('We couldn’t open $url')));
  }
}

/// The pages someone agrees to, each opening on a tap.
class TermsLinks extends StatelessWidget {
  const TermsLinks({super.key});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        for (final (label, url) in const [
          ('Terms', termsUrl),
          ('Community rules', rulesUrl),
          ('Privacy policy', privacyUrl),
        ])
          TextButton(onPressed: () => openSitePage(context, url), child: Text(label)),
      ],
    );
  }
}

/// The box someone ticks before they can use FamilyLine.
class AgreeToTerms extends StatelessWidget {
  const AgreeToTerms({super.key, required this.agreed, required this.onChanged});

  final bool agreed;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return Column(
      children: [
        CheckboxListTile(
          value: agreed,
          onChanged: onChanged == null ? null : (value) => onChanged(value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'I agree to the terms, the community rules and the privacy policy.',
          ),
          subtitle: const Text(
            'If you are not an adult, your parent or guardian must agree too.',
          ),
        ),
        const TermsLinks(),
      ],
    );
  }
}
