// Host side of integration_test/perf_test.dart: writes the reported data to
// build/<QUOIT_PERF_OUT>.json (default: perf).
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) => writeResponseData(
    data,
    testOutputFilename: Platform.environment['QUOIT_PERF_OUT'] ?? 'perf',
  ),
);
