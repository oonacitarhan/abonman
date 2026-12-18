import 'package:abonman/core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'policy_text.dart';
import 'shared.dart';

class PolicyPage extends StatelessWidget {
  const PolicyPage({super.key, this.terms = false, this.support = false});
  final bool terms;

  /// Shows the help and support page instead of a legal text.
  final bool support;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        support
            ? 'Yardım ve destek'
            : terms
            ? 'Kullanım şartları'
            : 'Gizlilik politikası',
      ),
    ),
    body: SafeArea(
      child: DetailWidth(
        child: ListView(
          padding: pagePadding,
          children: [
            if (terms && !support) ...[const Text(termsIntro), sectionGap],
            for (final entry
                in (support
                        ? supportText
                        : terms
                        ? termsText
                        : privacyText)
                    .entries) ...[
              SectionTitle(entry.key),
              const SizedBox(height: 6),
              Text(
                entry.value,
                style: TextStyle(
                  color: context.c.secondary,
                  fontSize: 16,
                  height: 1.45,
                ),
              ),
              sectionGap,
            ],
            if (support)
              ActionButton(
                'E-posta gönder',
                icon: LucideIcons.mail,
                onPressed: () =>
                    emailSupport(context, subject: 'Abonman destek'),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Opens the mail app addressed to support. Shows the address when no mail
/// app is available, so the player can still copy it.
Future<void> emailSupport(
  BuildContext context, {
  required String subject,
  String body = '',
}) async {
  final uri = Uri(
    scheme: 'mailto',
    path: supportEmail,
    query: Uri(
      queryParameters: {'subject': subject, if (body.isNotEmpty) 'body': body},
    ).query.replaceAll('+', '%20'),
  );
  final opened = await launchUrl(uri).catchError((_) => false);
  if (!opened && context.mounted) {
    toast(context, 'E-posta uygulaması açılamadı. Adres: $supportEmail');
  }
}
