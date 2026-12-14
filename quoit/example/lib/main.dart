import 'dart:io';

import 'package:flutter/material.dart';
import 'package:quoit/quoit.dart';

// A tour of how to set Quoit up. Run it against a local ingest (see
// README.md in this folder) and open the reporter with the floating button.

// Quoit.runZoned also records print() output for reports. Wrap ALL of main in
// it, so ensureInitialized and runApp run inside the zone. Without it, reports
// still carry debugPrint output and errors.
void main() => Quoit.runZoned(() {
  runApp(
    Quoit(
      // Public: safe to ship in the app. From the dashboard, Settings → Apps.
      projectKey: 'pk_dev_acmeshop00000000',
      // Where reports go. HTTPS is required in release builds; plain http is
      // accepted only for local development in debug and profile builds
      // (localhost, or http://10.0.2.2:8787 from the Android emulator).
      endpoint: 'http://localhost:8787',
      // Who is reporting. Guests are anonymous (the default); if testers are
      // signed in to your app, tell Quoit so your team sees who reported:
      // reporter: QuoitReporter.identified(userId: user.id, email: user.email),
      options: QuoitOptions(
        // Shake opens the reporter on tester installs and debug builds. The
        // simulator and desktop have no accelerometer, so this app also shows
        // the floating button. Quoit.show() (see the button below) opens it
        // from your own UI.
        showButton: true,
        // Raise or lower if shaking is too easy or too hard.
        // shakeSensitivity: QuoitShakeSensitivity.low,
        // OFF by default: records the app's HTTP requests (method, URL,
        // status, timing, redacted headers and bodies). It wraps the app's
        // HTTP clients, so it is your choice. Clients created before Quoit
        // starts (for example in main) are not captured; "Make a test
        // request" below creates its client later, so it appears in reports.
        captureNetwork: true,
        // Extra names to remove from logs and network data on the device, on
        // top of the built-in rules (tokens, cookies, emails, cards).
        redaction: const QuoitRedaction(
          headers: {'X-Tenant-Secret'},
          keys: {'iban'},
        ),
        // Widget types painted black in screenshots, app-wide. Password fields
        // and QuoitMask (below) are masked without any setup.
        // maskSelectors: {CardNumberField},
        // Match the reporter to your brand. Optional: without it the reporter
        // keeps its own neutral look.
        theme: const QuoitTheme(accent: Color(0xFF3F51B5)),
        // Linked from the reporter's "what is sent" line.
        privacyPolicyUrl: Uri.parse('https://example.com/privacy'),
        // The "Is this fixed?" card for testers whose fix is ready. Default on.
        // verification: false,
      ),
      // Fixes delivered by code push (Shorebird) need the quoit_shorebird
      // package: fixInstaller: ShorebirdFixInstaller(),
      child: const ExampleApp(),
    ),
  );
});

/// Minimal host app used for manual testing and the SDK size budget.
class ExampleApp extends StatelessWidget {
  /// Creates the example app.
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quoit example',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      // Records the screens the tester visited before the report. One
      // observer per navigator.
      navigatorObservers: [QuoitNavigatorObserver()],
      routes: {
        '/details': (_) => Scaffold(
          appBar: AppBar(title: const Text('Details')),
          body: const Center(child: Text('A second screen')),
        ),
      },
      home: Scaffold(
        appBar: AppBar(title: const Text('Quoit example')),
        body: Center(
          child: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Shake the device to report a bug.'),
                const SizedBox(height: 24),
                // Masked automatically in screenshots (obscureText).
                const TextField(
                  obscureText: true,
                  decoration: InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 24),
                const TextButton(
                  onPressed: _demoRequest,
                  child: Text('Make a test request'),
                ),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () =>
                        Navigator.of(context).pushNamed('/details'),
                    child: const Text('Open a second screen'),
                  ),
                ),
                const SizedBox(height: 24),
                // Masked explicitly.
                const QuoitMask(
                  child: Text('Account: DE89 3704 0044 0532 0130 00'),
                ),
              ],
            ),
          ),
        ),
        floatingActionButton: const FloatingActionButton.extended(
          onPressed: Quoit.show,
          icon: Icon(Icons.bug_report),
          label: Text('Report a bug'),
        ),
      ),
    );
  }
}

/// A request for the network log; the token is redacted in reports. The
/// print shows up in the report's logs (and the token in it is redacted too).
Future<void> _demoRequest() async {
  // ignore: avoid_print, demonstrates print() capture.
  print('Demo request with token=demo-secret');
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://localhost:8787/healthz?token=demo-secret&page=1'),
    );
    await (await request.close()).drain<void>();
  } on Object {
    // The local edge may not be running; the failure is captured too.
  } finally {
    client.close();
  }
}
