import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:leo_speak/features/auth/auth_api.dart';
import 'package:leo_speak/features/lesson/application/lesson_controller.dart';
import 'package:leo_speak/features/lesson/presentation/step_trial_page.dart';
import 'package:leo_speak/features/lesson/application/trial_atmosphere.dart';
import 'package:leo_speak/features/lesson/application/trial_wake_listener.dart';
import 'package:leo_speak/features/lesson/presentation/weather_atmosphere.dart';

class _TrialFiles {
  final files = <String, List<int>>{};
  final requests = <String, int>{};

  Map<String, Object> add(String path, Object value) {
    final bytes = files[path] = utf8.encode(jsonEncode(value));
    return {
      'path': path,
      'bytes': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
    };
  }

  void seed() {
    final feedback = add('feedback-pools.json', {
      'schema': 'snow-speaks.step-feedback-pools/1',
      'pools': {
        for (final category in [
          'correct',
          'wordCorrection',
          'unclear',
          'uncertain',
          'openFirstRetry',
          'openReference',
          'openDemo',
          'deferred',
          'closing',
        ])
          category: [],
      },
    });
    add('index.json', {
      'schema': 'snow-speaks.step-catalog/1',
      'feedbackPools': feedback,
      'lessons': [
        for (final id in ['U01-01', 'U02-01', 'U02-02'])
          {
            ...add('lessons/$id.json', {
              'schema': 'snow-speaks.step-lesson/1',
              'id': id,
              'title': id,
              'steps': [
                {
                  'id': 's1',
                  'board': {'en': 'Hello.'},
                  'practice': {'mode': 'repeat', 'target': 'Hello.'},
                },
              ],
            }),
            'id': id,
            'title': id,
            'url': 'lessons/$id.json',
          },
      ],
    });
  }

  AuthApi api({
    Future<http.Response?> Function(String, int)? fault,
    http.Response Function(http.Request)? wake,
  }) => AuthApi(
    origin: Uri.parse('https://example.test'),
    client: MockClient((request) async {
      final fullPath = request.url.path;
      if (fullPath.endsWith('/trial-wake') && wake != null)
        return wake(request);
      const root = '/content/';
      if (!fullPath.startsWith(root)) return http.Response('{}', 404);
      final path = fullPath.substring(root.length);
      final attempt = requests.update(path, (n) => n + 1, ifAbsent: () => 1);
      final override = await fault?.call(path, attempt);
      if (override != null) return override;
      return http.Response.bytes(files[path]!, 200);
    }),
  );
}

class _WelcomeCapture extends TrialWakeCapture {
  _WelcomeCapture(super.listener);
  var starts = 0, stops = 0;

  @override
  Future<void> start() async => starts++;

  @override
  Future<void> release() async {
    stops++;
    listener.dispose();
  }

  void speak() {
    listener.add(Uint8List(21000), 0.9);
    listener.add(Uint8List(16000), 0);
  }
}

Future<void> _mount(
  WidgetTester tester,
  AuthApi auth, {
  TrialWeather? weather,
  TrialWakeCapture Function(TrialWakeListener)? welcomeCaptureFactory,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(844, 390);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final avatar = LessonController();
  addTearDown(avatar.dispose);
  addTearDown(auth.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: StepTrialPage(
        auth: auth,
        sharedController: avatar,
        weather: weather,
        welcomeCaptureFactory: welcomeCaptureFactory,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _openCourses(WidgetTester tester) async {
  await tester.tap(find.byTooltip('课程'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'hello wake activates the egg and releases capture before selecting a course',
    (tester) async {
      final requests = <http.Request>[];
      final auth = (_TrialFiles()..seed()).api(
        wake: (request) {
          requests.add(request);
          return http.Response('{"egg":"rain"}', 200);
        },
      );
      final weather = TrialWeather(auth, now: () => DateTime(2026, 12, 8));
      addTearDown(weather.dispose);
      final captures = <_WelcomeCapture>[];
      await _mount(
        tester,
        auth,
        weather: weather,
        welcomeCaptureFactory: (listener) {
          final capture = _WelcomeCapture(listener);
          captures.add(capture);
          return capture;
        },
      );
      expect(find.text('hello'), findsOneWidget);
      final capture = captures.single;
      expect(capture.starts, 1);
      capture.speak();
      await tester.pump();
      await tester.pump();
      expect(requests.single.bodyBytes, hasLength(21000));
      expect(weather.value, WeatherAtmosphereMode.rain);
      await _openCourses(tester);
      expect(capture.stops, 1);
      capture.speak();
      await tester.tap(find.widgetWithText(ListTile, 'U01-01'));
      await tester.pump();
      expect(find.byType(StepTrialPanel), findsOneWidget);
      expect(captures, hasLength(1));
      expect(requests, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'two ready courses stay selectable during one failure and retry only the failed course',
    (tester) async {
      final files = _TrialFiles()..seed();
      final third = Completer<http.Response?>();
      const failed = 'lessons/U02-02.json';
      final auth = files.api(
        fault: (path, attempt) async {
          if (path == failed && attempt == 1) return third.future;
          return null;
        },
      );
      await _mount(tester, auth);
      await _openCourses(tester);
      expect(find.widgetWithText(ListTile, 'U01-01'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'U02-01'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'U02-02'), findsNothing);

      third.complete(http.Response('Unavailable', 503));
      await tester.pumpAndSettle();
      expect(find.text('部分课程暂时未能加载。').last, findsOneWidget);
      expect(find.widgetWithText(ListTile, 'U01-01'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'U02-01'), findsOneWidget);
      final retry = find.descendant(
        of: find.byType(Dialog),
        matching: find.text('重试加载'),
      );
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'U02-02'), findsOneWidget);
      expect(retry, findsNothing);
      expect(files.requests['index.json'], 1);
      expect(files.requests['lessons/U01-01.json'], 1);
      expect(files.requests['lessons/U02-01.json'], 1);
      expect(files.requests[failed], 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'selection retries a failed public index in the background and later selections reuse it',
    (tester) async {
      final files = _TrialFiles()..seed();
      final recovery = Completer<http.Response?>();
      const feedback = 'feedback-pools.json';
      final auth = files.api(
        fault: (path, attempt) async {
          if (path != feedback) return null;
          if (attempt == 1) return http.Response('Unavailable', 503);
          return recovery.future;
        },
      );
      await _mount(tester, auth);
      expect(files.requests[feedback], 1);
      await _openCourses(tester);
      await tester.tap(find.widgetWithText(ListTile, 'U01-01'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(files.requests[feedback], 2);
      expect(find.byType(StepTrialPanel), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);

      recovery.complete(null);
      await tester.pump(const Duration(milliseconds: 300));
      await _openCourses(tester);
      await tester.tap(find.widgetWithText(ListTile, 'U02-01'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(files.requests[feedback], 2);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'dynamic catalog supports >3 courses, maintenance status, and hot refresh without app rebuild',
    (tester) async {
      final files = _TrialFiles()..seed();
      final indexMap = jsonDecode(utf8.decode(files.files['index.json']!))
          as Map<String, dynamic>;
      final lessons = List<Map<String, dynamic>>.from(
        (indexMap['lessons'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      lessons.add({
        'id': 'U03-01',
        'title': '维护课样板',
        'status': 'maintenance',
        'maintenanceMessage': '本课语音正在升级',
      });
      files.add('index.json', {...indexMap, 'lessons': lessons});

      final auth = files.api();
      await _mount(tester, auth);
      await _openCourses(tester);
      expect(find.text('部分课程暂时未能加载。'), findsNothing);
      expect(find.widgetWithText(ListTile, 'U01-01'), findsOneWidget);
      expect(find.text('维护课样板'), findsOneWidget);
      expect(find.text('维护中'), findsOneWidget);
      expect(find.text('本课语音正在升级'), findsOneWidget);

      // Hot-publish a 4th & 5th live course on the content server
      for (final id in ['U04-01', 'U04-02']) {
        lessons.add({
          ...files.add('lessons/$id.json', {
            'schema': 'snow-speaks.step-lesson/1',
            'id': id,
            'title': '新发课$id',
            'steps': [
              {
                'id': 's1',
                'board': {'en': 'Hi.'},
                'practice': {'mode': 'repeat', 'target': 'Hi.'},
              },
            ],
          }),
          'id': id,
          'title': '新发课$id',
          'status': 'published',
          'url': 'lessons/$id.json',
        });
      }
      files.add('index.json', {
        ...indexMap,
        'globalMaintenance': {'enabled': true, 'message': '今晚23点例行升级'},
        'lessons': lessons,
      });

      await tester.tap(find.byTooltip('刷新课程'));
      await tester.pumpAndSettle();
      expect(find.text('新发课U04-01'), findsOneWidget);
      expect(find.text('新发课U04-02'), findsOneWidget);
      expect(find.text('今晚23点例行升级'), findsAtLeastNWidgets(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
