# quoit_contracts

Data models and validation for the [Quoit](https://quoit.dev) report format and API. The
[`quoit`](https://pub.dev/packages/quoit) Flutter SDK uses them to build and check reports before
they leave the device; you do not need to depend on this package directly.

The models are generated from Quoit's contract schemas, so the SDK and the Quoit service always
agree on the format. Each model parses JSON strictly and rejects unknown or invalid values.

## License

MIT. See [LICENSE](LICENSE).
