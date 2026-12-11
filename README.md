# Quoit for Flutter

In-app bug reporting for Flutter teams. A tester shakes the phone, marks up a screenshot and
describes what went wrong; your team gets a report with the device, build, recent logs and the
steps that led there. When a fix is ready, the tester who reported the bug is asked on their own
phone whether it works.

**Developer preview.** The `0.1.0-dev` versions are for evaluation, not for production apps yet. A
project key comes with early access: see [quoit.dev](https://quoit.dev).

| Package | What it is | pub.dev |
| --- | --- | --- |
| [`quoit`](quoit) | The SDK: wrap your app in `Quoit(...)` | [quoit](https://pub.dev/packages/quoit) |
| [`quoit_contracts`](quoit_contracts) | The report format's models, used by the SDK | [quoit_contracts](https://pub.dev/packages/quoit_contracts) |
| [`quoit_shorebird`](quoit_shorebird) | Optional: deliver fixes with Shorebird code push | [quoit_shorebird](https://pub.dev/packages/quoit_shorebird) |

## Install

```sh
flutter pub add quoit:^0.1.0-dev.1
```

Then follow the [`quoit` README](quoit/README.md) to set up the project key and endpoint.

## About this repository

A read-only copy of the SDK, published from Quoit's main repository with each release: the package
folders are exactly what pub.dev ships. Comments that cite `ADR-NNNN` refer to Quoit's internal
design records. Questions, contributions and security reports: [dev@quoit.dev](mailto:dev@quoit.dev).

- [Delivering fixes with Shorebird](docs/shorebird-verification.md), with the
  [`quoit-verify` GitHub Action](.github/actions/quoit-verify/action.yml).
- `contract-fixtures/` holds the shared report-format fixtures the contract tests run against.
- Tests: `flutter pub get` here, then `flutter test` in a package.

## License

MIT, © 2026 Aethelon Labs LLC. See [LICENSE](LICENSE).
