import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:leo_speak/core/avatar/scene/course_resources.dart';
import 'package:leo_speak/core/avatar/trial_studio_light.dart';
import 'package:leo_speak/features/auth/auth_api.dart';
import 'package:leo_speak/features/auth/auth_gate.dart';
import 'package:leo_speak/features/auth/door_login_stage.dart';
import 'package:leo_speak/features/lesson/domain/course_catalog.dart';
import 'package:leo_speak/features/lesson/presentation/step_trial_page.dart';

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

  testWidgets(
    'entry door ignores stale saved studioTimeMode and uses live local-clock gradient',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'trial.studioTimeMode': 'night',
      });
      final api = AuthApi(
        origin: Uri.parse('https://example.test'),
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AuthGate(api: api, prepareScene: false)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final stage = tester.widget<DoorLoginStage>(
        find.byType(DoorLoginStage),
      );
      expect(stage.portalGradient, trialStudioGradient(DateTime.now().hour));
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !const bool.fromEnvironment('SNOW_STEP_TRIAL', defaultValue: true),
  );

  for (final courseCount in [1, 3, 5]) {
    testWidgets(
      'returning trial login opens a $courseCount-course trial without touching formal history',
      (tester) async {
        expect(
          const bool.fromEnvironment('SNOW_STEP_TRIAL', defaultValue: true),
          true,
          reason: 'Formal /scene/ defaults SNOW_STEP_TRIAL to true',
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
          files['/content/lessons/$id.json'] = bytes;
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
            } else if (request.url.path == '/api/auth/learning/progress') {
              response = {
                'epoch': 'formal723-reset-20261125',
                'courses': [
                  {
                    'course': 'sample-0',
                    'completed': false,
                    'lastStep': 's01',
                    'resumeStepIndex': 0,
                    'passedSteps': ['s01'],
                    'supportedSteps': <String>[],
                    'reviewSteps': <String>['s01'],
                  },
                ],
                'reviewItems': <Map<String, dynamic>>[],
              };
            } else if (request.url.path == '/api/auth/learning/batch') {
              response = {'accepted': 1};
            } else if (request.url.path == '/api/auth/learning/summary') {
              response = {
                'learningMs': 7200000,
                'averageDailyHours': 0.5,
                'chapters': 1,
                'courses': 1,
                'confirmedWords': 6,
                'completedCourses': 1,
                'learningDays': 3,
                'resolvedReviews': 1,
                'reviewItems': [
                  {
                    'course': 'sample-0',
                    'courseTitle': '样板课0',
                    'stepId': 's01',
                    'target': 'pen',
                    'promptZh': '笔',
                  },
                ],
                'trend': <Map<String, dynamic>>[],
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
        for (
          var i = 0;
          i < 20 && find.byType(StepTrialPage).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(find.byType(StepTrialPage), findsOneWidget);
        expect(find.byTooltip('课程'), findsOneWidget);
        expect(find.byTooltip('设置'), findsOneWidget);
        await tester.tap(find.byTooltip('课程'));
        await tester.pump(const Duration(milliseconds: 300));
        for (var i = 0; i < courseCount; i++) {
          expect(find.text('样板课$i'), findsOneWidget);
        }
        expect(find.text('通过 1 题 · 1 项待复习'), findsOneWidget);
        expect(find.text('hello'), findsOneWidget);
        expect(
          requests.contains('/api/auth/learning/progress'),
          isTrue,
        );
        expect(
          requests.where((path) => path.endsWith('/content')),
          isEmpty,
        );
        if (courseCount == 1) {
          await tester.tap(find.byTooltip('关闭'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('设置'));
          await tester.pumpAndSettle();
          expect(find.text('2.00'), findsOneWidget);
          expect(find.text('已完成 1 节课'), findsOneWidget);
          expect(find.text('待复习表达'), findsOneWidget);
          expect(find.text('pen'), findsOneWidget);
          await tester.ensureVisible(find.text('去复习'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('去复习'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(StepTrialPanel), findsOneWidget);
        }
        final preferences = await SharedPreferences.getInstance();
        expect(preferences.getString(historyKey), history);
        expect(find.byTooltip('彩蛋'), findsNothing);
        expect(find.byTooltip('课程'), findsOneWidget);
        expect(find.byTooltip('设置'), findsOneWidget);
        expect(preferences.getBool('formal723-local-history-reset'), isNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        api.dispose();
      },
      skip: !const bool.fromEnvironment('SNOW_STEP_TRIAL', defaultValue: true),
    );
  }

  const trial = bool.fromEnvironment('SNOW_STEP_TRIAL', defaultValue: true);
  testWidgets('slow restore starts the phone shard assembly exactly once', (
    tester,
  ) async {
    final api = AuthApi(
      origin: Uri.parse('https://example.test'),
      client: MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 800));
        return http.Response(
          request.url.path.endsWith('/status')
              ? '{"smsReady":true,"testMode":true}'
              : '{"user":null}',
          200,
        );
      }),
    );
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AuthGate(api: api, prepareScene: false)),
    );
    final stage = find.byType(DoorLoginStage);
    final canvas = find
        .descendant(of: stage, matching: find.byType(CustomPaint))
        .first;
    Object? shard;
    var starts = 0, wasLive = false;
    for (var frame = 0; frame < 295; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final dynamic painter = tester.widget<CustomPaint>(canvas).painter;
      final shards = painter.assembleShards as List;
      if (shards.isNotEmpty) {
        if (!wasLive) {
          starts++;
          shard = shards.first;
        }
        expect(shards.first, same(shard));
      }
      wasLive = shards.isNotEmpty;
      if (frame == 140) {
        expect(
          tester.widget<DoorLoginStage>(stage).step,
          DoorLoginStep.opening,
        );
        expect(shards, isEmpty);
      }
    }
    expect(starts, 1);
    expect(tester.widget<DoorLoginStage>(stage).step, DoorLoginStep.phone);
    expect(find.byType(TextField), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !trial);
  const account = {
    'id': 'fixture-v42',
    'nickname': '老朋友',
    'phoneMasked': '138****0001',
  };

  for (final route in [
    'register',
    'returning',
    'need_nickname',
    'need_nickname_back',
    'direct_enter',
    'restored',
  ]) {
    testWidgets('V42 door flow $route', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final requests = <String>[];
      final api = AuthApi(
        origin: Uri.parse('https://example.test'),
        client: MockClient((request) async {
          final path = request.url.path;
          requests.add(path);
          final response = switch (path) {
            '/api/auth/status' => {'smsReady': true, 'testMode': true},
            '/api/auth/me' => {'user': route == 'restored' ? account : null},
            '/api/auth/code' => switch (route) {
              'need_nickname' || 'need_nickname_back' => {
                'status': 'need_nickname',
                'registrationToken': 'proof',
              },
              'direct_enter' => {'status': 'direct_enter', 'user': account},
              _ => {
                'status': 'need_code',
                'challengeId': 'challenge',
                'retryAfter': 60,
              },
            },
            '/api/auth/verify' =>
              route == 'returning'
                  ? {'user': account}
                  : {'registrationToken': 'proof'},
            '/api/auth/register' => {
              'user': {
                ...account,
                'nickname': (jsonDecode(request.body) as Map)['nickname'],
              },
            },
            _ => {},
          };
          return http.Response(
            jsonEncode(response),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AuthGate(api: api, prepareScene: false)),
      );
      final door = find.byType(DoorLoginStage);
      DoorLoginStage stage() => tester.widget<DoorLoginStage>(door);
      Future<void> frames(int count) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      Future<void> text(String value) async {
        await frames(127);
        final field = find.descendant(
          of: door,
          matching: find.byType(TextField),
        );
        expect(field, findsOneWidget);
        await tester.enterText(field, value);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await frames(2);
      }

      if (route == 'restored') {
        await frames(6);
        expect(stage().fastWelcome, isTrue);
        expect(find.byType(StepTrialPage), findsNothing);
        await tester.tapAt(const Offset(24, 24));
        await frames(3);
      } else {
        await frames(130);
        expect(stage().step, DoorLoginStep.phone);
        await text('13800000001');
        if (route == 'need_nickname_back') {
          expect(stage().step, DoorLoginStep.nickname);
          stage().onBackFromNickname();
          await frames(2);
          expect(stage().step, DoorLoginStep.phone);
          expect(stage().phoneController.text, '13800000001');
          expect(requests.where((path) => path.endsWith('/verify')), isEmpty);
          await tester.pumpWidget(const SizedBox.shrink());
          return;
        }
        if (!['direct_enter', 'need_nickname'].contains(route)) {
          expect(stage().step, DoorLoginStep.code);
          if (route == 'register') {
            stage().onBackFromCode();
            await frames(2);
            expect(stage().step, DoorLoginStep.phone);
            expect(stage().phoneController.text, '13800000001');
            await text('13800000001');
          }
          await text('8888');
        }
        if (['register', 'need_nickname'].contains(route)) {
          expect(stage().step, DoorLoginStep.nickname);
          if (route == 'register') {
            stage().onBackFromNickname();
            await frames(2);
            expect(stage().step, DoorLoginStep.code);
            await text('8888');
          }
          await text('新朋友');
        }
        expect(stage().step, DoorLoginStep.entering);
        expect(
          stage().returningNickname,
          route == 'register' || route == 'need_nickname' ? '新朋友' : '老朋友',
        );
        expect(find.byType(StepTrialPage), findsNothing);
        await frames(125);
      }
      expect(find.byType(StepTrialPage), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 520));
      await tester.pump();
      expect(door, findsNothing);
      expect(
        requests.where((path) => path == '/api/auth/code').length,
        route == 'restored' ? 0 : 1,
      );
      expect(
        requests.contains('/api/auth/verify'),
        route == 'register' || route == 'returning',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !trial);
  }
}
