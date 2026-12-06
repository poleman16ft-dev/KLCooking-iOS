import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Short in-app guide. Full version: docs/IOS-SETUP.md in the repo.
class SetupGuideScreen extends StatelessWidget {
  const SetupGuideScreen({super.key});

  static const steps = <(String, String, String?)>[
    ('Nothing needed to start', 'Recipes, photos, cook mode with timers, text and link import, public Google Sheet import, and cookbook files all work with no setup.', null),
    ('Turn on Google Drive backup (optional)', 'Open Google Cloud Console, create a project, turn on the Google Drive API (and Google Sheets API for private sheets).', 'https://console.cloud.google.com/apis/library'),
    ('Create an iOS sign-in client', 'Credentials, Create credentials, OAuth client ID, type iOS, bundle ID com.klventures.klcooking. Copy the client ID.', 'https://console.cloud.google.com/apis/credentials'),
    ('Put the client ID in the app', 'Developers: set GOOGLE_IOS_CLIENT_ID and the reversed client ID in ios/Runner/Info.plist, then rebuild. Details are in docs/IOS-SETUP.md in the GitHub repo.', null),
    ('Sharing links (optional)', 'Enter your web address and a Google API key in Settings, Sharing, to share recipes by link and open shared ones.', null),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Setup guide')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        for (var i = 0; i < steps.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${i + 1}. ${steps[i].$1}', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(steps[i].$2),
                if (steps[i].$3 != null)
                  TextButton(onPressed: () => launchUrl(Uri.parse(steps[i].$3!), mode: LaunchMode.externalApplication), child: const Text('Open page')),
              ]),
            ),
          ),
      ]),
    );
  }
}
