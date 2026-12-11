// Device performance of the SDK against the same app without it.
// Built twice by the sdk-perf workflow, with and without
// --dart-define=QUOIT_PERF_SDK=true, in profile mode on an Android emulator;
// scripts/perf-compare.mjs compares alternating runs. See test_driver/perf_driver.dart.
// It switches on the SDK's remote config directly, which is internal.
// ignore_for_file: invalid_use_of_internal_member
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/quoit_widget.dart' show debugQuoitRemoteConfig;
import 'package:vm_service/vm_service.dart' as vm;
import 'package:vm_service/vm_service_io.dart' as vm_io;

const _withSdk = bool.fromEnvironment('QUOIT_PERF_SDK');

/// VM objects that are compiled code or its metadata. They grow with the
/// app's binary (governed by the size budget), not with what the SDK
/// allocates at runtime (the 2 MB memory budget covers runtime objects).
/// Deliberately narrow: strings, lists and types count as runtime, which
/// errs on the strict side.
const _codeClasses = {
  'InstructionsSection', 'Instructions', 'Code', 'PcDescriptors', //
  'CodeSourceMap', 'CompressedStackMaps', 'ExceptionHandlers',
  'LocalVarDescriptors', 'ObjectPool', 'Function', 'ClosureData',
  'FfiTrampolineData', 'Field', 'Class', 'PatchClass', 'Library', 'Script',
  'Namespace', 'KernelProgramInfo', 'LibraryPrefix', 'LoadingUnit',
  'WeakSerializationReference', 'TypeParameters',
};

/// Dart heap and external memory of this isolate after a full GC, through
/// the VM service: far more stable than RSS on an emulator. Returns the total,
/// the part that is compiled code and metadata, and the largest classes by
/// retained bytes (to explain a difference). Null if the VM service is
/// unavailable.
Future<(int, int, Map<String, int>)?> _dartHeapAfterGc() async {
  final info = await developer.Service.getInfo();
  final uri = info.serverWebSocketUri;
  if (uri == null) return null;
  final service = await vm_io.vmServiceConnectUri(uri.toString());
  try {
    final isolateId = developer.Service.getIsolateId(Isolate.current);
    if (isolateId == null) return null;
    final profile = await service.getAllocationProfile(isolateId, gc: true);
    final usage = profile.memoryUsage;
    if (usage == null) return null;
    final members = profile.members ?? const <vm.ClassHeapStats>[];
    var code = 0;
    for (final m in members) {
      if (m.classRef?.library == null &&
          _codeClasses.contains(m.classRef?.name)) {
        code += m.bytesCurrent ?? 0;
      }
    }
    final classes = <String, int>{
      for (final m in members)
        if ((m.bytesCurrent ?? 0) > 0)
          '${m.classRef?.library?.uri ?? '?'}::${m.classRef?.name ?? '?'}':
              m.bytesCurrent!,
    };
    final top =
        (classes.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
            .take(60);
    return (
      (usage.heapUsage ?? 0) + (usage.externalUsage ?? 0),
      code,
      Map.fromEntries(top),
    );
  } on vm.RPCError {
    return null;
  } finally {
    await service.dispose();
  }
}

Widget _host() => MaterialApp(
  home: Scaffold(
    body: ListView.builder(
      key: const Key('list'),
      itemCount: 2000,
      itemBuilder: (_, i) => ListTile(
        leading: CircleAvatar(child: Text('${i % 100}')),
        title: Text('Row $i'),
        subtitle: Text('Details for row $i'),
      ),
    ),
  ),
);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    // Real frames on the real clock: timings are what users would get.
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.benchmarkLive;

  testWidgets('scroll and idle cost', (tester) async {
    // Measure an active SDK (hooks, buffers, shake), as with a project whose
    // remote config allows everything; no edge runs in the perf job.
    debugQuoitRemoteConfig = RemoteConfig.allowAll;
    Widget wrapped() => Quoit(
      projectKey: 'pk_dev_acmeshop00000000',
      // No report is made, so nothing is sent.
      endpoint: 'http://10.0.2.2:8787',
      child: _host(),
    );

    // SDK variant: first the bare host in this same process, so the runtime
    // memory the SDK adds is measured with identical code loaded (no offset
    // from a different binary).
    (int, int, Map<String, int>)? heapBeforeSdk;
    if (_withSdk) {
      await tester.pumpWidget(_host());
      await tester.pumpAndSettle();
      await Future<void>.delayed(const Duration(seconds: 2));
      heapBeforeSdk = await _dartHeapAfterGc();
    }

    await tester.pumpWidget(_withSdk ? wrapped() : _host());
    await tester.pumpAndSettle();
    // Let post-first-frame work finish (storage lookup, shake subscription).
    await Future<void>.delayed(const Duration(seconds: 2));

    // Idle: frames only when something asks for one (benchmarkLive pumps every
    // vsync, which made bare and SDK apps both draw ~60 frames per second).
    // The SDK must not add a single frame.
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    var idleFrames = 0;
    void onTimings(List<FrameTiming> timings) => idleFrames += timings.length;
    SchedulerBinding.instance.addTimingsCallback(onTimings);
    await Future<void>.delayed(const Duration(seconds: 5));
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    final rss = ProcessInfo.currentRss;
    final heap = await _dartHeapAfterGc();
    binding.framePolicy =
        LiveTestWidgetsFlutterBindingFramePolicy.benchmarkLive;

    final list = find.byKey(const Key('list'));
    await binding.watchPerformance(() async {
      for (var i = 0; i < 4; i++) {
        await tester.fling(list, const Offset(0, -3000), 5000);
        await tester.pumpAndSettle();
        await tester.fling(list, const Offset(0, 3000), 5000);
        await tester.pumpAndSettle();
      }
    }, reportKey: 'scroll');

    binding.reportData = {
      ...?binding.reportData,
      'with_sdk': _withSdk,
      'idle_frames': idleFrames,
      'rss_bytes': rss,
      'dart_heap_bytes': heap?.$1,
      // Same process, same code: what wrapping the host in Quoit added.
      'sdk_runtime_bytes': heap != null && heapBeforeSdk != null
          ? heap.$1 - heapBeforeSdk.$1
          : null,
      'dart_code_bytes': heap?.$2,
      'heap_classes': heap?.$3,
    };
  });
}
