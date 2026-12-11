# Verifying fixes on the reporter's phone with Shorebird

> **Preview.** Not yet generally available: it has not been tested on a real Shorebird release.
> Delivering fixes as a new build link works without it.

When a pull request that fixes a Quoit report is merged, your CI publishes a Shorebird patch
on that report's own track. Only the reporter's device follows that track. Their app installs
the patch, asks for a restart, then asks "Is this fixed?". The answer closes or reopens the GitHub
issue.

Quoit never holds your Shorebird credentials: patching runs in your own CI.

## 1. The app

Add the `quoit_shorebird` add-on next to `quoit` (both are on pub.dev as a developer preview:
`flutter pub add quoit:^0.1.0-dev.1 quoit_shorebird:^0.1.0-dev.1`) and pass its installer:

```dart
Quoit(
  projectKey: 'pk_live_...',
  endpoint: 'https://ingest.example.com',
  fixInstaller: ShorebirdFixInstaller(),
  child: const MyApp(),
)
```

Ship testers a build made with `shorebird release`; patches need the Shorebird engine. In builds
made with `flutter build`, nothing is installed and no patch is offered.

## 2. A token for CI

In the dashboard, an owner or admin creates a token under **Settings → Agent access**, choosing
**Deliver Shorebird fixes only (CI)**. It can deliver fixes and nothing else: it cannot read
reports, and coding agents cannot use it. Store it as the repository secret `QUOIT_TOKEN`, next to
your `SHOREBIRD_TOKEN`.

## 3. The workflow

```yaml
name: Quoit verify
on:
  pull_request:
    types: [closed]
jobs:
  verify:
    if: github.event.pull_request.merged
    runs-on: ubuntu-latest # macos-latest for ios
    steps:
      # Pin every action to a full commit SHA: this job holds your Shorebird token, which can
      # publish code to every user of your app.
      - uses: actions/checkout@<full commit sha> # v4
      - uses: shorebirdtech/setup-shorebird@<full commit sha> # v1
        with:
          cache: true
      - uses: quoit-dev/quoit-flutter/.github/actions/quoit-verify@<full commit sha of a release tag>
        with:
          api-url: https://ingest.example.com
          token: ${{ secrets.QUOIT_TOKEN }}
          platform: android
        env:
          SHOREBIRD_TOKEN: ${{ secrets.SHOREBIRD_TOKEN }}
```

The Action:
1. asks Quoit which reports from devices on `platform` the PR fixes (`GET /v1/fixes/pending`;
   run one job per platform you ship);
2. runs `shorebird patch <platform> --track=bugloop-<fix id>` for each, with the reporter's
   release (`--release-version`) when Quoit knows it;
3. reports the patch number (`POST /v1/fixes/delivered`).

It reads the patch number from Shorebird's success line (`Published Patch N`). Pass extra flags,
such as `--flavor=prod`, with `shorebird-args`. A fix that fails to patch does not stop the
others; the job fails at the end and names it. Rerunning the job is safe: the same patch number
reported again changes nothing.

The Action keeps the Quoit token out of the build: `shorebird patch` (and Gradle, CocoaPods and
build hooks under it) runs without it, and curl reads it from stdin, not its command line.
Reports from builds Quoit knows no release for (no build number in the report) are skipped:
patching another release would ask the tester about code they never got.

## What testers see

1. "A fix for your report is ready", with **Install the fix** or **Later**.
2. "Restart the app to apply the fix".
3. On the next launch, with the patch running: "Is this fixed?", with **Fixed** or **Still
   broken** (an optional note) side by side, or **Try it first**, which shrinks the question to a
   small "Is it fixed?" pill so they can use the app before answering.

After "Fixed", promote the patch to your stable track in Shorebird if you want every user to get
it. Quoit does not do that for you.
