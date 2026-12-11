/// Shorebird code push for Quoit (ADR-0014).
///
/// ```dart
/// Quoit(
///   projectKey: 'pk_live_...',
///   endpoint: 'https://ingest.example.com',
///   fixInstaller: ShorebirdFixInstaller(),
///   child: const MyApp(),
/// )
/// ```
///
/// Your CI patches each report's own track (the `quoit-verify` GitHub
/// Action), so only the reporter's device gets the candidate fix.
library;

export 'src/shorebird_fix_installer.dart' show ShorebirdFixInstaller;
