import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/core/avatar/scene/course_resources.dart';
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/auth/auth_gate.dart';
import 'package:snow_speaks/features/lesson/domain/course_catalog.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_page.dart';
import 'package:snow_speaks/features/lesson/presentation/step_trial_page.dart';

void main() {
  test('step bootstrap satisfies avatar readiness without installing formal content', () async {
    var requests = 0;
    final original = [...courseCatalog];
    final resource = CourseResources(
      client: MockClient((_) async {
        requests++;
        return http.Response('{}', 500);
      }),
    );
    resource.initializeStepTrial();
    resource.initializeStepTrial();
    await resource.ready.future;
    expect(resource.formal, true);
    expect(resource.release, isNull);
    expect(resource.assets, isEmpty);
    expect(resource.catalog, isEmpty);
    expect(courseCatalog, original);
    expect(requests, 0);
    resource.client.close();
  });

  for (final courseCount in [1, 3]) {
    testWidgets(
      'returning trial login opens a $courseCount-course trial without touching formal history',
      (tester) async {
        expect(
          const bool.fromEnvironment('SNOW_STEP_TRIAL'),
          true,
          reason: 'Run with --dart-define=SNOW_STEP_TRIAL=true',
        );
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const historyKey = 'account:trial-user:U01-01';
        const history = '{"version":1,"courseId":"U01-01","position":12}';
        SharedPreferences.setMockInitialValues({historyKey: history});
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) async => null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final requests = <String>[];
        final files = <String, List<int>>{};
        final entries = <Map<String, dynamic>>[];
        for (var i = 0; i < courseCount; i++) {
          final id = 'sample-$i';
          final bytes = utf8.encode(
            jsonEncode({
              'schema': 'snow-speaks.step-lesson/1',
              'id': id,
              'title': '样板课$i',
              'steps': [
                {
                  'id': 's01',
                  'board': {'en': 'pen', 'zh': '笔'},
                  'practice': {'mode': 'repeat', 'target': 'pen'},
                },
              ],
            }),
          );
          files['/scene/step-trial/assets/step-trial/lessons/$id.json'] = bytes;
          entries.add({
            'id': id,
            'title': '样板课$i',
            'url': 'lessons/$id.json',
            'sha256': sha256.convert(bytes).toString(),
          });
        }
        final api = AuthApi(
          origin: Uri.parse('https://example.test'),
          client: MockClient((request) async {
            requests.add(request.url.path);
            Object response;
            if (request.url.path == '/api/auth/status') {
              response = {'smsReady': true, 'testMode': false};
            } else if (request.url.path == '/api/auth/me') {
              response = {
                'user': {
                  'id': 'trial-user',
                  'nickname': '学习者',
                  'phoneMasked': '199****0000',
                },
              };
            } else if (request.url.path.endsWith('/index.json')) {
              response = {
                'schema': 'snow-speaks.step-catalog/1',
                'lessons': entries,
              };
            } else if (files.containsKey(request.url.path)) {
              return http.Response.bytes(files[request.url.path]!, 200);
            } else {
              throw StateError('Unexpected request: ' + request.url.path);
            }
            return http.Response(
              jsonEncode(response),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        await tester.pumpWidget(
          MaterialApp(home: AuthGate(api: api, prepareScene: false)),
        );
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(find.byType(StepTrialPage), findsOneWidget);
        expect(find.byType(LessonPage), findsNothing);
        expect(find.byTooltip('课程'), findsOneWidget);
        expect(find.byTooltip('设置'), findsOneWidget);
        await tester.tap(find.byTooltip('课程'));
        await tester.pump(const Duration(milliseconds: 300));
        for (var i = 0; i < courseCount; i++) {
          expect(find.text('样板课$i'), findsOneWidget);
        }
        expect(find.text('hello'), findsOneWidget);
        expect(
          requests.where(
            (path) => path.contains('/learning/') || path.endsWith('/content'),
          ),
          isEmpty,
        );
        final preferences = await SharedPreferences.getInstance();
        expect(preferences.getString(historyKey), history);
        expect(preferences.getBool('formal723-local-history-reset'), isNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        api.dispose();
      },
      skip: !const bool.fromEnvironment('SNOW_STEP_TRIAL'),
    );
  }
}
