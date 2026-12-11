# quoit_shorebird

Delivers a fix to the tester who reported the bug, with [Shorebird](https://shorebird.dev) code
push, so they can check it on their own phone before anyone else gets it.

> **Preview.** Fix delivery by code push is not yet generally available. Delivering fixes as a new
> build (TestFlight, Firebase App Distribution, Google Play testing) works without this package.

## How it works

1. A pull request that fixes a report is merged.
2. Your CI publishes a Shorebird patch on that report's own track, `bugloop-<fix id>`. Only the
   reporter's device follows that track.
3. The tester's app offers to install the fix, asks for a restart, then asks "Is this fixed?".
4. The answer goes to your team and closes or reopens the GitHub issue.

Quoit never holds your Shorebird credentials: patching runs in your own CI.

## Set up

Pass the installer to `Quoit` (from the `quoit` package):

```dart
import 'package:quoit/quoit.dart';
import 'package:quoit_shorebird/quoit_shorebird.dart';

Quoit(
  projectKey: 'pk_live_...',
  endpoint: 'https://ingest.example.com',
  fixInstaller: ShorebirdFixInstaller(),
  child: const MyApp(),
)
```

Ship testers builds made with `shorebird release`. In builds made with `flutter run` or
`flutter build` there is no Shorebird engine, so nothing is installed and no patch is offered.

The CI side (a delivery-only token and the `quoit-verify` GitHub Action) comes with early access;
see [quoit.dev](https://quoit.dev).
