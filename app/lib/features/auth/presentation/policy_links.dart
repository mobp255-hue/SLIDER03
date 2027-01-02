import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class PolicyLinks extends StatelessWidget {
  const PolicyLinks({super.key});

  static const pages = {
    'Privacy Policy': 'privacy.html',
    'Terms of Service': 'terms.html',
    'Account deletion': 'delete-account.html',
  };

  Future<void> _open(BuildContext context, String path) async {
    try {
      final uri = Uri.https('mobp255-hue.github.io', '/SLIDER03/$path');
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Device may not have a browser.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text(
              'Could not open the link. For help, email mobp255@gmail.com.')),
    );
  }

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final entry in pages.entries)
            TextButton(
              onPressed: () => _open(context, entry.value),
              child: Text(entry.key),
            ),
        ],
      );
}
