import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:snow_speaks/features/lesson/application/trial_memory.dart';
import 'package:snow_speaks/features/lesson/application/trial_voice_postcard.dart';
import 'package:snow_speaks/features/lesson/application/trial_voice_capsule.dart';

import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:snow_speaks/features/auth/auth_api.dart';
import 'package:snow_speaks/features/lesson/application/lesson_controller.dart';
import 'package:snow_speaks/features/lesson/presentation/lesson_layout.dart';
import 'package:snow_speaks/features/lesson/presentation/step_trial_page.dart';
import 'package:snow_speaks/features/lesson/application/lesson_session.dart';
import 'package:snow_speaks/features/lesson/application/trial_classroom_effects.dart';
import 'package:snow_speaks/features/lesson/presentation/weather_atmosphere.dart';
import 'package:snow_speaks/features/lesson/application/trial_feedback_bank.dart';
import 'package:snow_speaks/features/lesson/application/trial_feedback_deck.dart';
import 'package:snow_speaks/features/lesson/application/step_asset_reader.dart';
import 'package:snow_speaks/features/lesson/application/speaking_session.dart';
import 'package:snow_speaks/features/lesson/application/step_player.dart';
import 'package:snow_speaks/features/lesson/application/step_haptics.dart';
import 'package:snow_speaks/features/lesson/application/step_address_prefix.dart';
import 'package:snow_speaks/core/avatar/scene/step_playback_contract.dart';
import 'package:snow_speaks/core/avatar/scene/trial_motion.dart';
import 'package:snow_speaks/features/lesson/application/leo_classroom_address.dart';

const _trialVersion =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _trialServerSession = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

class _Play {
  _Play(this.id, this.from, this.step);
  final String id;
  final double from;
  final Map<String, dynamic> step;
  final completed = Completer<bool>();
  void finish([bool value = true]) {
    if (!completed.isCompleted) completed.complete(value);
  }
}

class _Player extends Fake implements StepPlayer {
  final plays = <_Play>[];
  final cached = <Map<String, dynamic>>[];
  final optionalPrepared = <String>[];
  Future<Uint8List>? optionalMedia;
  final failingIds = <String>{};
  bool autoStart = true, prefixReady = true;
  @override
  bool get playing => plays.isNotEmpty && !plays.last.completed.isCompleted;
  final warmedTones = <String>{};
  @override
  bool lastPlaybackNamed = false;
  @override
  bool addressReady(StepAddressPrefix prefix) => prefixReady;
  @override
  Future<void> warmAddress(StepAddressPrefix prefix) async {
    warmedTones.add(prefix.hash);
  }

  int stopped = 0, preparations = 0;
  int duplexRequests = 0;
  final events = <String>[];
  final effectBarriers = <StepEffect, Completer<void>>{};
  Completer<void>? _activeEffect;
  int effectCancellations = 0;
  String route = 'auto';
  bool disposed = false;
  Completer<void>? preparationBarrier;
  Completer<void>? drainBarrier;
  @override
  Future<void> drainOutput() async {
    await drainBarrier?.future;
  }

  @override
  bool prepared = false;
  @override
  bool hasClip(Map<String, dynamic> clip) => prepared;
  @override
  void Function(bool)? onPlaybackChanged;
  @override
  void Function(Map<String, dynamic>)? onClipStarted;
  @override
  Future<void> playEffect(StepEffect effect) async {
    events.add('effect:${effect.name}:$route');
    onPlaybackChanged?.call(true);
    final barrier = _activeEffect = effectBarriers[effect];
    await barrier?.future;
    if (identical(_activeEffect, barrier)) _activeEffect = null;
    onPlaybackChanged?.call(false);
    events.add('ended:${effect.name}');
  }

  @override
  Future<void> get effectsDrained async {
    await _activeEffect?.future;
  }

  @override
  void cancelEffects() {
    effectCancellations++;
    final active = _activeEffect;
    if (active != null && !active.isCompleted) active.complete();
  }

  @override
  double seconds = 0;
  @override
  Future<void> unlock() async {}
  @override
  Future<void> warmFeedback() async {}
  @override
  Future<Uint8List> prepareOptionalFeedback(Map<String, dynamic> clip) async {
    optionalPrepared.add(clip['id'] as String);
    return await optionalMedia ?? Uint8List(0);
  }

  @override
  void useDuplexSession() {
    if (route != 'play-and-record') {
      duplexRequests++;
      route = 'play-and-record';
      events.add('route:$route');
    }
  }

  @override
  void usePlaybackSession() {
    route = 'playback';
    events.add('route:$route');
  }

  @override
  Map<String, dynamic>? phoneticClip(String symbol) => _audio('ipa-$symbol');

  @override
  Future<void> prefetch(List<Map<String, dynamic>> steps, int index) async {}
  @override
  Future<void> prepareLesson(
    Map<String, dynamic> lesson, {
    Future<Map<String, dynamic>?>? addressPreparation,
    void Function(Map<String, dynamic>)? onAddressesReady,
  }) async {
    preparations++;
    await preparationBarrier?.future;
    if (disposed) return;
    final pack = await addressPreparation;
    if (pack != null) {
      onAddressesReady?.call(Map<String, dynamic>.from(pack['clips'] as Map));
    }
    cached.addAll(
      (lesson['replays'] as Map).values.cast<Map<String, dynamic>>(),
    );
    prepared = true;
  }

  @override
  Future<bool> play(Map<String, dynamic> step, {double from = 0}) {
    final value = _Play(step['id'] as String, from, step);
    plays.add(value);
    events.add('voice:${value.id}:$route');
    lastPlaybackNamed = step['addressPrefix'] != null;
    if (failingIds.contains(value.id))
      value.completed.completeError(StateError('Isolated unavailable audio'));
    else if (autoStart)
      onClipStarted?.call(step);
    return value.completed.future;
  }

  // Intentionally permit late completion after stop to exercise the actual
  // LessonSession generation guard rather than relying on the player double.
  @override
  void stop() {
    stopped++;
    final barriers = effectBarriers.values.toList();
    effectBarriers.clear();
    for (final barrier in barriers) {
      if (!barrier.isCompleted) barrier.complete();
    }
  }

  @override
  void dispose() {
    disposed = true;
    for (final play in plays) {
      play.finish(false);
    }
  }

  @override
  Future<void> release() async => dispose();
}

class _Speaking extends Fake implements SpeakingSession {
  _Speaking(this._answer, this.inputError);
  final void Function(SpeakingResult) _answer;
  bool _paused = false, _wanted = false;
  SpeakingResult? _heldResult;
  void answer(SpeakingResult result) {
    if (_paused) {
      _heldResult = result;
    } else {
      _answer(result);
    }
  }

  final void Function(String) inputError;
  final began = <({String step, bool early})>[];
  int waits = 0, pauses = 0, cancellations = 0, capturePreparations = 0;
  int captureReleases = 0;
  int _generation = 0;
  final suspended = <int>[], resumed = <int>[], resumeAttempts = <int>[];
  Completer<void>? capturePreparationBarrier, resumeBarrier, releaseBarrier;
  bool teacherPlaying = false;
  List<String>? audioEvents;
  String? resumeFailure;
  @override
  String? get trialSessionId => _trialServerSession;
  bool disposed = false;
  @override
  final wordFeedback = ValueNotifier<List<Map<String, dynamic>>>(const []);
  @override
  final transcript = ValueNotifier<String>('');
  @override
  final modelAnswer = ValueNotifier<String>('');
  @override
  final feedback = ValueNotifier<String>('');
  @override
  final active = ValueNotifier<bool>(false);
  @override
  final voiceDetected = ValueNotifier<bool>(false);
  @override
  final micLevel = ValueNotifier<double>(0);
  @override
  bool get canIdleNudge => active.value && !voiceDetected.value && !_paused;
  @override
  void setTeacherPlaying(bool playing) => teacherPlaying = playing;
  @override
  Future<void> prepareCapture() async {
    capturePreparations++;
    await capturePreparationBarrier?.future;
  }

  @override
  Future<void> begin(
    String lesson,
    String step,
    Map<String, dynamic> practice, {
    bool early = false,
  }) async {
    _generation++;
    active.value = true;
    began.add((step: step, early: early));
  }

  @override
  void showModelAnswer() => modelAnswer.value = 'A pen, please.';

  @override
  void waitForAnswer() {
    waits++;
  }

  @override
  void cancel() {
    cancellations++;
    _generation++;
    active.value = false;
  }

  @override
  int suspendForModel() {
    final token = ++_generation;
    suspended.add(token);
    active.value = false;
    return token;
  }

  @override
  Future<void> resumeAfterModel(int token) async {
    resumeAttempts.add(token);
    await resumeBarrier?.future;
    if (disposed || token != _generation) return;
    if (resumeFailure != null) {
      feedback.value = resumeFailure!;
      throw StateError(resumeFailure!);
    }
    resumed.add(token);
    active.value = true;
  }

  @override
  Future<void> pause() async {
    pauses++;
    _paused = true;
    _wanted = active.value;
    active.value = false;
  }

  @override
  Future<void> resume() async {
    _paused = false;
    active.value = _wanted;
    final held = _heldResult;
    _heldResult = null;
    if (held != null) _answer(held);
  }

  @override
  Future<void> releaseCapture() async {
    captureReleases++;
    audioEvents?.add('release:start');
    await releaseBarrier?.future;
    audioEvents?.add('release:done');
  }

  @override
  Future<void> resumeCaptureAfterBackground() async {}
  @override
  Future<void> release() async => dispose();

  @override
  void dispose() {
    disposed = true;
    _generation++;
    wordFeedback.dispose();
    transcript.dispose();
    modelAnswer.dispose();
    feedback.dispose();
    active.dispose();
    voiceDetected.dispose();
    micLevel.dispose();
  }
}

Map<String, dynamic> _audio(String id) => {
  'id': id,
  'board': {'en': 'A pen, please.', 'zh': '请给我笔。'},
};
Map<String, dynamic> _practice(String id, [String mode = 'repeat']) => {
  'id': id,
  'board': {'en': 'A pen, please.', 'zh': '请给我笔。'},
  'practice': <String, dynamic>{
    'mode': mode,
    if (mode == 'repeat') 'target': 'A pen, please.',
    if (mode == 'open') 'modelAnswers': ['A pen, please.'],
  },
};

class _Haptics implements StepHaptics {
  final effects = <StepEffect>[];
  final barriers = <StepEffect, Completer<void>>{};
  Completer<void>? _active;
  int cancellations = 0;

  @override
  Future<void> play(StepEffect effect) async {
    effects.add(effect);
    final active = _active = barriers[effect];
    await active?.future;
    if (identical(_active, active)) _active = null;
  }

  @override
  Future<void> get drained async {
    await _active?.future;
  }

  @override
  void cancel() {
    cancellations++;
  }
}

class _CapsuleStore implements TrialVoiceCapsuleStore {
  final entries = <String, TrialVoiceCapsuleEntry>{};
  @override
  Future<TrialVoiceCapsuleEntry?> rememberFirst(
    TrialVoiceCapsuleEntry entry,
  ) async {
    final before = entries[entry.key];
    if (before == null) entries[entry.key] = entry;
    return before;
  }
}

class _Rig {
  _Rig(
    List<Map<String, dynamic>> steps, {
    Map<String, dynamic> feedback = const {},
    Map<String, dynamic> addresses = const {},
    Map<String, dynamic> extraReplays = const {},
    Map<String, dynamic> extraReplies = const {},
    String nickname = '',
    LeoClassroomAddress? leoAddress,
    Map<String, dynamic> openRetryPools = const {},
    TrialFeedbackBank? feedbackBank,
    String courseId = 'trial-pen',
    Map<String, dynamic>? Function()? readyAddresses,
    MockClient? client,
    Duration idleNudgeDelay = const Duration(milliseconds: 7500),
    Duration wordPlaybackGap = const Duration(milliseconds: 800),
    List<Map<String, dynamic>> extraVocabulary = const [],
    void Function()? onSnowEasterEgg,
    void Function(WeatherAtmosphereMode)? onAtmosphereEasterEgg,
    TrialClassroomEffects? classroomEffects,
    TrialMemory? memory,
    bool previewReunion = false,
    DateTime Function() localNow = DateTime.now,
    TrialVoiceCapsule? voiceCapsule,
    bool previewCapsule = false,
    bool Function()? inSnow,
    double Function()? snowChance,
  }) {
    api = AuthApi(
      origin: Uri.parse('https://example.test'),
      client:
          client ??
          MockClient((_) async => throw StateError('No network in this test')),
    );
    session = LessonSession(
      avatar: avatar,
      api: api,
      root: Uri.parse('https://example.test/assets/'),
      lesson: {
        'id': courseId,
        'packageVersion': _trialVersion,
        'title': '向身边的人借一支笔',
        'steps': steps,
        'feedback': feedback,
        'addresses': addresses,
        'replyClips': {'ok': _audio('reply-ok'), ...extraReplies},
        'replays': {
          ...extraReplays,
          'pen': {
            ..._audio('replay-pen'),
            'board': {'en': 'pen', 'zh': '笔'},
            'audio': {
              'url': 'existing-pen.mp3',
              'sha256': 'cached-pen',
              'bytes': 200,
            },
            'focusTimeline': [
              [0.1, 'pen', 0],
              [0.4, '', null],
            ],
          },
        },
        'vocabulary': [
          {
            'word': 'pen',
            'ipa': '/pen/',
            'wordClass': '名词',
            'replayKey': 'pen',
          },
          ...extraVocabulary,
        ],
      },
      openRetryPools: openRetryPools,
      feedbackBank: feedbackBank,
      readyAddresses: readyAddresses,
      nickname: nickname,
      leoAddress: leoAddress,
      idleNudgeDelay: idleNudgeDelay,
      wordPlaybackGap: wordPlaybackGap,
      haptics: haptics,
      onSnowEasterEgg: onSnowEasterEgg,
      onAtmosphereEasterEgg: onAtmosphereEasterEgg,
      classroomEffects: classroomEffects,
      memory: memory,
      previewReunion: previewReunion,
      localNow: localNow,
      voiceCapsule: voiceCapsule,
      previewCapsule: previewCapsule,
      inSnow: inSnow,
      snowChance: snowChance,
      playerFactory: (_) => player,
      speakingFactory: (answer, inputError) =>
          speaking = _Speaking(answer, inputError)..audioEvents = player.events,
    );
  }
  final avatar = LessonController();
  final player = _Player();
  final haptics = _Haptics();
  late final AuthApi api;
  late final _Speaking speaking;
  late final LessonSession session;
  bool _closed = false;
  void dispose() {
    if (!_closed) {
      _closed = true;
      session.dispose();
    }
    avatar.dispose();
    api.dispose();
  }

  void closeSession() {
    if (!_closed) {
      _closed = true;
      session.dispose();
    }
  }
}

Future<void> _flush() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.value();
  }
}

_Rig _sayCorrectionRig({bool singleWord = false}) {
  final step = _practice('say-turn');
  step['practice']['target'] = singleWord ? 'Say.' : 'Say again?';
  step['board'] = {
    'en': singleWord ? 'Say.' : 'Say again?',
    'zh': singleWord ? '说' : '再说一次？',
  };
  return _Rig(
    [step, _audio('after-say')],
    feedback: {
      'wordCorrection': [_audio('explicit-word-guide')],
    },
    extraReplays: {
      'say': {
        ..._audio('isolated-say'),
        'focusTimeline': [
          [.14, 'say', 0],
          [.55, '', null],
        ],
      },
      'say again?': {
        ..._audio('whole-say-again'),
        'focusTimeline': [
          [.18, 'Say', 0],
          [.62, 'again', 0],
          [1.22, '', null],
        ],
      },
    },
  );
}

void _markSayWrong(_Rig rig) => rig.speaking.answer(
  const SpeakingResult(
    passed: false,
    confirmed: true,
    words: [
      {'word': 'say', 'status': 'wrong', 'position': 0},
    ],
  ),
);

_Rig _dialogueHandoffRig() {
  final repeatRequest = _practice('s33', 'open');
  repeatRequest['practice']['replyKeys'] = ['guest-reply'];
  final reportName = _practice('s37', 'open');
  reportName['practice']['leadInReplyClipId'] = 'guest-reply';
  reportName['practice']['contextClipId'] = 'clerk';
  reportName['practice']['promptClipId'] = 'report-prompt';
  return _Rig(
    [repeatRequest, reportName],
    feedback: {
      'correct': [_audio('correct-feedback')],
      'deferred': [_audio('deferred-feedback')],
    },
    extraReplies: {
      'guest-reply': _audio('guest-says-pat'),
      'clerk': _audio('clerk-asks-name'),
      'report-prompt': _audio('invite-name-report'),
    },
  );
}

Map<String, dynamic> _v23NamePack() => {
  'clips': {
    for (final tone in ['cheer', 'warm'])
      tone: [
        {
          'text': '莉莉',
          'audio': {'sha256': tone},
          'visemes': [
            {'time': 0.0, 'id': 1},
            {'time': 0.2, 'id': 0},
          ],
        },
      ],
  },
  'bytes': {'cheer': Uint8List(5), 'warm': Uint8List(5)},
};

TrialFeedbackBank _testBank(Map<String, dynamic> pools) => TrialFeedbackBank(
  RemoteStepAssetReader(Uri.parse('https://example.test/assets/')),
)..deck = TrialFeedbackDeck(pools);

void main() {
  for (final shardArrives in [false, true]) {
    testWidgets(
      shardArrives
          ? 'slow optional MP3 has the remainder of the 1200 ms budget'
          : 'slow optional shard expires at 1200 ms without consuming the clip',
      (tester) async {
        final shard = Completer<http.Response>();
        final media = Completer<Uint8List>();
        final files = <String, List<int>>{};
        Map<String, Object> store(String path, Object value) {
          final bytes = files[path] = utf8.encode(jsonEncode(value));
          return {
            'path': path,
            'bytes': bytes.length,
            'sha256': sha256.convert(bytes).toString(),
          };
        }

        final descriptor = store('feedback-pools.json', {
          'schema': 'snow-speaks.step-feedback-pools/2',
          'pools': {
            for (final category in TrialFeedbackBank.coreCategories)
              category: [],
          },
          'lazyPools': {
            for (final category in TrialFeedbackBank.categories)
              if (!TrialFeedbackBank.coreCategories.contains(category))
                category: store('pools/$category.json', {
                  'schema': 'snow-speaks.step-feedback-category/1',
                  'category': category,
                  'clips': [
                    if (category == 'leoPoke')
                      {
                        ..._audio('poke-one'),
                        'audio': {'sha256': 'poke-one'},
                        'visemes': [0, 0, .125, 7],
                      },
                  ],
                }),
          },
        });
        final client = MockClient((request) async {
          final path = request.url.path.substring('/assets/'.length);
          if (path == 'pools/leoPoke.json') return shard.future;
          return http.Response.bytes(files[path]!, 200);
        });
        final bank = TrialFeedbackBank(
          RemoteStepAssetReader(
            Uri.parse('https://example.test/assets/'),
            client: client,
          ),
        );
        addTearDown(bank.dispose);
        addTearDown(client.close);
        await bank.load(descriptor);

        final rig = _Rig([_practice('turn')], feedbackBank: bank);
        addTearDown(rig.dispose);
        rig.player.optionalMedia = media.future;
        await rig.session.start();
        expect(rig.session.waiting, isTrue);
        final effectsBefore = rig.player.events
            .where((event) => event.startsWith('effect:micReady'))
            .length;
        rig.session.pokeLeo(LeoPokeZone.head);
        expect(rig.speaking.active.value, isFalse);
        expect(rig.haptics.effects.last, StepEffect.pass);
        await tester.pump(const Duration(milliseconds: 700));
        if (shardArrives) {
          shard.complete(
            http.Response.bytes(files['pools/leoPoke.json']!, 200),
          );
          await tester.pump();
          expect(rig.player.optionalPrepared, ['poke-one']);
        }
        await tester.pump(const Duration(milliseconds: 499));
        expect(rig.speaking.active.value, isFalse);
        await tester.pump(const Duration(milliseconds: 1));
        expect(rig.session.waiting, isTrue);
        expect(rig.speaking.active.value, isTrue);
        expect(rig.player.plays, isEmpty);
        expect(
          rig.player.events.where(
            (event) => event.startsWith('effect:micReady'),
          ),
          hasLength(effectsBefore),
        );

        if (!shardArrives) {
          shard.complete(
            http.Response.bytes(files['pools/leoPoke.json']!, 200),
          );
        }
        media.complete(Uint8List(1));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          rig.player.plays,
          isEmpty,
          reason: 'late optional audio must never play',
        );
        rig.session.pokeLeo(LeoPokeZone.body);
        await tester.pump();
        expect(rig.player.plays.single.id, 'poke-one');
        rig.player.plays.single.finish();
        await tester.pump();
        expect(rig.speaking.active.value, isTrue);
        rig.closeSession();
      },
    );
  }

  test('idle nudges suspend capture, wait out audio and stop after two on the same prompt', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedbackBank: _testBank({
        'idleNudge': [_audio('nudge-1'), _audio('nudge-2'), _audio('nudge-3')],
      }),
      idleNudgeDelay: const Duration(milliseconds: 22),
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    expect(rig.avatar.renderIdle, false);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(rig.player.plays, hasLength(1));
    expect(rig.speaking.active.value, false);
    expect(rig.speaking.suspended, hasLength(1));
    final drain = rig.player.drainBarrier = Completer<void>();
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.speaking.resumeAttempts, isEmpty);
    drain.complete();
    await _flush();
    expect(rig.speaking.active.value, true);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(rig.player.plays, hasLength(2));
    expect(rig.player.plays.map((play) => play.id).toSet(), hasLength(2));
    rig.player.plays.last.finish();
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(rig.speaking.active.value, true);
    expect(rig.player.plays, hasLength(2));
  });

  test('voice onset and overlay cancel the idle timer', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedbackBank: _testBank({
        'idleNudge': [_audio('nudge')],
      }),
      idleNudgeDelay: const Duration(milliseconds: 18),
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.voiceDetected.value = true;
    rig.speaking.voiceDetected.value = false;
    await Future<void>.delayed(const Duration(milliseconds: 32));
    expect(rig.player.plays, isEmpty);
    rig.session.pauseForOverlay();
    await Future<void>.delayed(const Duration(milliseconds: 32));
    expect(rig.player.plays, isEmpty);
  });

  test('best passed original is retained, playback and review audio interrupt each other', () async {
    final rig = _Rig(
      [_practice('first'), _practice('second'), _practice('third')],
      extraReplays: {
        'hello there': {
          ..._audio('line'),
          'speech': {'text': 'Hello there!', 'lang': 'en'},
        },
      },
    );
    addTearDown(rig.dispose);
    final bytes = Uint8List(4000);
    final pcm = ByteData.sublistView(bytes);
    for (var i = 100; i < 3800; i += 2) {
      pcm.setInt16(i, 4200, Endian.little);
    }
    final wav = TrialVoicePostcard.trimCapture(bytes)!;
    SpeakingResult sample(String text, double score) => SpeakingResult(
      passed: true,
      postcard: TrialVoicePostcard(wav, text, score),
    );
    await rig.session.start();
    rig.speaking.answer(sample('First.', 88));
    rig.session.navigateCourse(1);
    await _flush();
    rig.speaking.answer(sample('Second.', 98));
    rig.session.navigateCourse(1);
    await _flush();
    rig.speaking.answer(sample('Third.', 92));
    rig.session.navigateCourse(1);
    await _flush();
    expect(rig.session.bestPostcard?.text, 'Second.');
    rig.session.togglePostcard();
    await _flush();
    expect(rig.session.postcardPlaying, isTrue);
    expect(rig.player.events.last, 'voice:learner-postcard:playback');
    expect(rig.player.plays.last.step['localPostcardWav'], isA<Uint8List>());
    rig.session.previewReview('hello there');
    await _flush();
    expect(rig.session.postcardPlaying, isFalse);
    expect(rig.player.events.last, 'voice:line:playback');
    rig.session.togglePostcard();
    await _flush();
    expect(rig.session.postcardPlaying, isTrue);
    rig.session.navigateCourse(1);
    expect(rig.session.postcardPlaying, isFalse);
  });

  testWidgets(
    'Leo tap only pokes during waiting and is ignored during passed feedback',
    (tester) async {
      final rig = _Rig([_practice('one'), _practice('two')]);
      addTearDown(rig.dispose);
      final motions = <String>[];
      rig.avatar.ready = true;
      rig.avatar.attach((command) {
        if (command['kind'] is String) motions.add(command['kind'] as String);
      });
      await rig.session.start();
      rig.session.pokeLeo(LeoPokeZone.head);
      expect(motions.where((kind) => kind == 'poke'), hasLength(1));
      await tester.pump(const Duration(seconds: 2));
      final pass = rig.player.effectBarriers[StepEffect.pass] =
          Completer<void>();
      rig.speaking.answer(const SpeakingResult(passed: true));
      expect(rig.session.phase, LessonPhase.feedback);
      final events = rig.player.events.length;
      rig.session.pokeLeo(LeoPokeZone.body);
      expect(rig.session.startSlowDemo(), isFalse);
      expect(rig.player.events, hasLength(events));
      expect(motions.where((kind) => kind == 'poke'), hasLength(1));
      pass.complete();
      await tester.pump(const Duration(seconds: 2));
      rig.session.dispose();
    },
  );

  test(
    'memory opening and clean comeback select the shared public voice decks',
    () async {
      SharedPreferences.setMockInitialValues({
        TrialMemory.strugglesKey: ['trial-pen:one'],
      });
      final memory = TrialMemory();
      final bank = _testBank({
        'reunionGreeting': [for (var i = 0; i < 50; i++) _audio('reunion-$i')],
        'comebackVictory': [for (var i = 0; i < 50; i++) _audio('victory-$i')],
      });
      addTearDown(bank.reader.dispose);
      addTearDown(bank.dispose);
      for (final pool in ['reunionGreeting', 'comebackVictory']) {
        expect(bank.deck!.upcoming(pool, 50), hasLength(50));
      }
      final rig = _Rig(
        [_practice('one')],
        feedbackBank: bank,
        memory: memory,
        previewReunion: true,
      );
      addTearDown(rig.dispose);
      final started = rig.session.start();
      await _flush();
      expect(rig.player.plays.single.id, startsWith('reunion-'));
      rig.player.plays.single.finish();
      await started;
      rig.speaking.answer(const SpeakingResult(passed: true));
      await _flush();
      expect(rig.player.plays.last.id, startsWith('victory-'));
      expect(
        (await SharedPreferences.getInstance()).getStringList(
          TrialMemory.strugglesKey,
        ),
        isEmpty,
      );
      rig.player.plays.last.finish();
    },
  );

  testWidgets(
    'soft voice only replaces unclear inside its thresholds and still resumes the turn',
    (tester) async {
      for (final (volume, expected) in [
        (0.0, false),
        (.019, false),
        (.02, true),
        (.139, true),
        (.14, false),
      ]) {
        final bank = _testBank({
          'softVoiceEncourage': [
            for (var i = 0; i < 50; i++) _audio('soft-$i'),
          ],
          'unclear': [_audio('unclear')],
        });
        final rig = _Rig([_practice('first')], feedbackBank: bank);
        final commands = <Map<String, Object?>>[];
        rig.avatar.ready = true;
        rig.avatar.attach(commands.add);
        await rig.session.start();
        rig.speaking.answer(
          SpeakingResult(passed: false, meanMicLevel: volume),
        );
        await tester.pump();
        expect(rig.player.plays.last.id.startsWith('soft-'), expected);
        expect(
          commands.any((row) => row['motion'] == TrialMotion.leanEarListen),
          expected,
        );
        expect(rig.speaking.active.value, isFalse);
        rig.player.plays.last.finish();
        await tester.pump();
        expect(rig.session.waiting, isTrue);
        expect(rig.session.currentStep['id'], 'first');
        rig.dispose();
        bank.dispose();
        bank.reader.dispose();
        await tester.pump();
      }
    },
  );

  testWidgets(
    'confident praise requires .42 and first pass and plays at most twice',
    (tester) async {
      final bank = _testBank({
        'confidentPraise': [
          for (var i = 0; i < 50; i++) _audio('confident-$i'),
        ],
        'correct': [_audio('correct')],
      });
      final rig = _Rig(
        List.generate(4, (i) => _practice('turn-$i')),
        feedbackBank: bank,
      );
      addTearDown(rig.dispose);
      addTearDown(bank.dispose);
      addTearDown(bank.reader.dispose);
      await rig.session.start();
      final praised = <String>[];
      for (final volume in [.419, .42, .6, .8]) {
        rig.speaking.answer(SpeakingResult(passed: true, meanMicLevel: volume));
        await tester.pump();
        final clip = rig.player.plays.last;
        praised.add(clip.id);
        clip.finish();
        await tester.pump();
      }
      expect(praised.first, 'correct');
      expect(praised[1], startsWith('confident-'));
      expect(praised[2], startsWith('confident-'));
      expect(praised[1], isNot(praised[2]));
      expect(praised.last, 'correct');
      rig.session.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'snow chat is quiet-only, half duplex, once per question and twice per lesson',
    (tester) async {
      final bank = _testBank({
        'snowAmbientChat': [
          for (var i = 0; i < 50; i++) _audio('snow-chat-$i'),
        ],
        'idleNudge': [_audio('idle')],
      });
      var snow = false;
      final rig = _Rig(
        List.generate(4, (i) => _practice('turn-$i')),
        feedbackBank: bank,
        idleNudgeDelay: const Duration(seconds: 2),
        inSnow: () => snow,
        snowChance: () => 0,
      );
      addTearDown(rig.dispose);
      addTearDown(bank.dispose);
      addTearDown(bank.reader.dispose);
      final motions = <Map<String, Object?>>[];
      rig.avatar.ready = true;
      rig.avatar.attach(motions.add);
      await rig.session.start();
      for (var i = 0; i < 4; i++) {
        snow = i > 0;
        await tester.pump(const Duration(seconds: 2));
        expect(rig.player.plays.last.id, 'idle');
        rig.player.plays.last.finish();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1101));
        final clip = rig.player.plays.last;
        final shouldChat = i == 1 || i == 2;
        expect(clip.id.startsWith('snow-chat-'), shouldChat);
        if (shouldChat) {
          expect(rig.speaking.active.value, isFalse);
          clip.finish();
          await tester.pump();
          expect(rig.session.waiting, isTrue);
          expect(rig.session.currentStep['id'], 'turn-$i');
          await tester.pump(const Duration(milliseconds: 1150));
          expect(rig.player.plays.last, same(clip));
        }
        if (i < 3) {
          rig.session.navigateCourse(1);
          await tester.pump();
        }
      }
      expect(
        motions.where((row) => row['motion'] == TrialMotion.snowMoment),
        hasLength(2),
      );
      expect(rig.session.passed, isEmpty);
      rig.session.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'capsule plays before and after with an interruptible 350 ms gap',
    (tester) async {
      final capsule = TrialVoiceCapsule('test', store: _CapsuleStore());
      final pcm = Uint8List(4096), data = ByteData.sublistView(pcm);
      for (var i = 0; i < pcm.length; i += 2) {
        data.setInt16(i, 4000, Endian.little);
      }
      final wav = TrialVoicePostcard.trimCapture(pcm)!;
      await capsule.consider(
        'trial-pen',
        'turn',
        TrialVoicePostcard(wav, 'Hello there!', 80),
        preview: false,
      );
      final rig = _Rig(
        [_practice('turn')],
        voiceCapsule: capsule,
        previewCapsule: true,
        extraReplays: {
          'hello there': {
            ..._audio('line'),
            'speech': {'text': 'Hello there!', 'lang': 'en'},
          },
        },
      );
      addTearDown(rig.dispose);
      await rig.session.start();
      rig.speaking.answer(
        SpeakingResult(
          passed: true,
          postcard: TrialVoicePostcard(wav, 'Hello there!', 94),
        ),
      );
      rig.session.navigateCourse(1);
      await tester.pump();
      expect(rig.session.voiceComparison?.beforePostcard.score, 80);
      rig.session.toggleVoiceCapsule();
      await tester.pump();
      expect(rig.player.events.last, 'voice:learner-capsule-0:playback');
      rig.player.plays.last.finish();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 349));
      expect(rig.player.events.last, 'voice:learner-capsule-0:playback');
      await tester.pump(const Duration(milliseconds: 1));
      expect(rig.player.events.last, 'voice:learner-capsule-1:playback');
      rig.session.previewReview('hello there');
      await tester.pump();
      expect(rig.session.capsulePlaying, isFalse);
      expect(rig.player.events.last, 'voice:line:playback');
      rig.session.toggleVoiceCapsule();
      await tester.pump();
      rig.player.plays.last.finish();
      await tester.pump();
      rig.session.togglePostcard();
      await tester.pump(const Duration(milliseconds: 360));
      expect(rig.session.capsulePlaying, isFalse);
      expect(rig.player.events.last, 'voice:learner-postcard:playback');
      rig.session.dispose();
      await tester.pump();
    },
  );

  test('cached review replay and vocabulary queue keep playback route and allow interruptions', () async {
    final rig = _Rig(
      [_practice('turn')],
      extraReplays: {
        'hello there': {
          ..._audio('line'),
          'speech': {'text': 'Hello there!', 'lang': 'en'},
        },
        'ink': {
          ..._audio('ink'),
          'speech': {'text': 'ink', 'lang': 'en'},
        },
      },
      extraVocabulary: const [
        {'word': 'ink', 'replayKey': 'ink'},
      ],
      wordPlaybackGap: const Duration(milliseconds: 24),
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.session.navigateCourse(1);
    await _flush();
    expect(
      rig.session.reviewLinks('再说 Hello there!').single.key,
      'hello there',
    );
    rig.session.previewReview('hello there');
    await _flush();
    expect(rig.player.events.last, 'voice:line:playback');
    rig.player.plays.last.finish();
    await _flush();
    rig.session.navigateCourse(1);
    rig.session.toggleVocabularyPlayback();
    await _flush();
    expect(rig.session.vocabularyWord, 'pen');
    expect(rig.player.events.last, 'voice:replay-pen:playback');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.vocabularyWord, 'pen');
    await Future<void>.delayed(const Duration(milliseconds: 38));
    expect(rig.session.vocabularyWord, 'ink');
    expect(rig.player.events.last, 'voice:ink:playback');
    rig.session.previewIpa('p');
    await _flush();
    expect(rig.session.vocabularyPlaying, false);
    expect(rig.player.events.last, 'voice:ipa-p:playback');
    rig.player.plays.last.finish();
    rig.session.toggleVocabularyPlayback();
    await _flush();
    rig.session.navigateCourse(-1);
    expect(rig.session.vocabularyPlaying, false);
    expect(rig.session.vocabularyWord, isNull);
  });

  test('summary releases the mic before playback mode, completion chime, and closing voice', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedback: {
        'closing': [_audio('farewell')],
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    final release = rig.speaking.releaseBarrier = Completer<void>();
    rig.session.navigateCourse(1);
    await _flush();
    expect(rig.session.phase, LessonPhase.complete);
    expect(rig.player.route, 'play-and-record');
    expect(rig.player.plays, isEmpty);
    final chime = rig.player.effectBarriers[StepEffect.complete] =
        Completer<void>();
    release.complete();
    await _flush();
    expect(
      rig.player.events,
      containsAllInOrder([
        'release:start',
        'release:done',
        'route:playback',
        'effect:complete:playback',
      ]),
    );
    expect(rig.player.plays, isEmpty);
    chime.complete();
    await _flush();
    expect(
      rig.player.events,
      containsAllInOrder(['ended:complete', 'voice:farewell:playback']),
    );
    rig.player.plays.last.finish();
    await _flush();
    rig.session.navigateCourse(1);
    rig.session.previewWord('pen');
    await _flush();
    expect(rig.player.events.last, 'voice:replay-pen:playback');
    rig.player.plays.last.finish();
    await _flush();
    rig.session.previewIpa('p');
    await _flush();
    expect(rig.player.events.last, 'voice:ipa-p:playback');
    rig.player.plays.last.finish();
    await _flush();
    await rig.session.start();
    expect(rig.player.route, 'play-and-record');
    expect(rig.speaking.began.length, 2);
  });

  test('a vocabulary preview requested during teardown also waits for playback mode', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedback: {
        'closing': [_audio('farewell')],
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    final release = rig.speaking.releaseBarrier = Completer<void>();
    rig.session.navigateCourse(1);
    rig.session.previewWord('pen');
    await _flush();
    expect(rig.player.plays, isEmpty);
    release.complete();
    await _flush();
    expect(
      rig.player.events,
      containsAllInOrder([
        'release:done',
        'route:playback',
        'voice:replay-pen:playback',
      ]),
    );
    expect(rig.player.events, isNot(contains('effect:complete:playback')));
  });

  test('the micReady run keeps initial and retried answer windows closed until it ends', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedback: {
        'unclear': [_audio('retry')],
      },
    );
    addTearDown(rig.dispose);
    final preparation = rig.player.preparationBarrier = Completer<void>();
    final starting = rig.session.start();
    await _flush();
    final first = rig.player.effectBarriers[StepEffect.micReady] =
        Completer<void>();
    preparation.complete();
    await _flush();
    expect(rig.speaking.teacherPlaying, isTrue);
    expect(rig.speaking.active.value, isFalse);
    expect(rig.speaking.began, isEmpty);
    first.complete();
    await starting;
    expect(rig.speaking.active.value, isTrue);
    rig.speaking.answer(const SpeakingResult(passed: false, confirmed: true));
    await _flush();
    expect(rig.player.events, contains('effect:softRetry:play-and-record'));
    final next = rig.player.effectBarriers[StepEffect.micReady] =
        Completer<void>();
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.speaking.teacherPlaying, isTrue);
    expect(rig.speaking.active.value, isFalse);
    expect(rig.speaking.resumeAttempts, isEmpty);
    next.complete();
    await _flush();
    expect(rig.speaking.active.value, isTrue);
    expect(rig.speaking.resumeAttempts.length, 1);
  });

  test('answer capture waits for both cues and disabled feedback leaves Leo available', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedback: {
        'unclear': [_audio('retry')],
      },
    );
    addTearDown(rig.dispose);
    final sound = rig.player.effectBarriers[StepEffect.micReady] =
        Completer<void>();
    final pulse = rig.haptics.barriers[StepEffect.micReady] = Completer<void>();
    final starting = rig.session.start();
    await _flush();
    expect(rig.haptics.effects, [StepEffect.micReady]);
    expect(rig.speaking.began, isEmpty);
    final cancels = rig.haptics.cancellations;
    rig.session.setFeedbackPreferences(soundEffects: false, haptics: false);
    expect(sound.isCompleted, true);
    expect(rig.player.effectCancellations, 1);
    expect(rig.haptics.cancellations, cancels + 1);
    await _flush();
    expect(rig.speaking.active.value, false);
    pulse.complete();
    await starting;
    expect(rig.speaking.active.value, true);

    rig.speaking.answer(const SpeakingResult(passed: false, confirmed: true));
    await _flush();
    expect(rig.player.plays.last.id, 'retry');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.speaking.active.value, true);
    expect(rig.haptics.effects, [StepEffect.micReady]);
    expect(rig.player.events.where((value) => value.startsWith('effect:')), [
      'effect:micReady:play-and-record',
    ]);
  });

  test(
    'repeat passes use pass, a third pass or an open pass celebrates',
    () async {
      final rig = _Rig(
        [
          _practice('first'),
          _practice('second'),
          _practice('third'),
          _practice('open', 'open'),
          _practice('after'),
        ],
        feedback: {
          'correct': [_audio('encouragement')],
        },
      );
      addTearDown(rig.dispose);
      await rig.session.start();
      for (var i = 0; i < 4; i++) {
        rig.speaking.answer(
          const SpeakingResult(passed: true, confirmed: true),
        );
        await _flush();
        rig.player.plays.last.finish();
        await _flush();
      }
      expect(
        rig.player.events.where(
          (event) => event.startsWith('effect:') && !event.contains('micReady'),
        ),
        [
          'effect:pass:play-and-record',
          'effect:pass:play-and-record',
          'effect:celebrate:play-and-record',
          'effect:celebrate:play-and-record',
        ],
      );
    },
  );

  test('cold opening plays a public recording without waiting, then cheer and warm use the same body paths', () async {
    final bank = _testBank({
      'opening': [_audio('opening-body')],
      'correct': [_audio('praise-body')],
      'closing': [_audio('closing-body')],
    });
    addTearDown(bank.reader.dispose);
    addTearDown(bank.dispose);
    final rig = _Rig(
      [_practice('one'), _audio('review')],
      nickname: '莉莉',
      readyAddresses: _v23NamePack,
      feedbackBank: bank,
    );
    addTearDown(rig.dispose);
    rig.player.prefixReady = false;
    final start = rig.session.start();
    await _flush();
    final opening = rig.player.plays.single;
    expect(opening.id, 'opening-body');
    expect(opening.step['addressPrefix'], isNull);
    expect(rig.player.warmedTones, {'cheer', 'warm'});
    expect(rig.speaking.active.value, isFalse);
    opening.finish();
    await start;

    rig.player.prefixReady = true;
    rig.speaking.answer(const SpeakingResult(passed: true, confirmed: true));
    await _flush();
    final praise = rig.player.plays.last;
    expect(praise.id, 'praise-body');
    expect((praise.step['addressPrefix'] as StepAddressPrefix).hash, 'cheer');
    expect(rig.speaking.active.value, isFalse);
    praise.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'review');
    rig.player.plays.last.finish();
    await _flush();
    final closing = rig.player.plays.last;
    expect(closing.id, 'closing-body');
    expect((closing.step['addressPrefix'] as StepAddressPrefix).hash, 'warm');
    expect(rig.player.plays.map((play) => play.id), [
      'opening-body',
      'praise-body',
      'review',
      'closing-body',
    ]);
  });

  test('one public 50-voice bag serves both named and plain turns across courses and refills without repeats', () async {
    final bank = _testBank({
      'correct': [for (var i = 0; i < 50; i++) _audio('praise-$i')],
    });
    addTearDown(bank.reader.dispose);
    addTearDown(bank.dispose);
    final leo = LeoClassroomAddress(trialMode: true);
    final played = <String>[], named = <bool>[];
    Future<void> takeTurns(String id, int turns) async {
      final rig = _Rig(
        [for (var i = 0; i <= turns; i++) _practice('p$i')],
        courseId: id,
        nickname: '莉莉',
        feedbackBank: bank,
        leoAddress: leo,
        readyAddresses: _v23NamePack,
      );
      try {
        await rig.session.start();
        for (var i = 0; i < turns; i++) {
          rig.speaking.answer(
            const SpeakingResult(passed: true, confirmed: true),
          );
          await _flush();
          final current = rig.player.plays.last;
          played.add(current.id);
          named.add(current.step['addressPrefix'] != null);
          expect(rig.speaking.active.value, isFalse);
          current.finish();
          await _flush();
        }
      } finally {
        rig.dispose();
      }
    }

    await takeTurns('course-one', 31);
    await takeTurns('course-two', 19);
    await takeTurns('course-three', 50);
    expect(played.take(50).toSet().length, 50);
    expect(played.skip(50).toSet().length, 50);
    expect(played[49], isNot(played[50]));
    expect(named, [for (var i = 0; i < 100; i++) i.isEven]);
  });

  test('open turn performs Leo context and Chinese hand-off before enabling answers, including direct re-entry', () async {
    final turn = _practice('response', 'open');
    turn['practice']['contextClipId'] = 'context';
    turn['practice']['promptClipId'] = 'prompt';
    turn['board'] = {'prompt': '轮到你回应', 'zh': '接过笔，向对方道谢'};
    final rig = _Rig(
      [turn],
      extraReplies: {
        'context': {
          ..._audio('context-voice'),
          'speech': {'lang': 'en', 'text': 'Here you are.'},
        },
        'prompt': {
          ..._audio('prompt-voice'),
          'speech': {'lang': 'zh', 'text': '笔拿到了，接着回应我。'},
        },
      },
    );
    addTearDown(rig.dispose);
    unawaited(rig.session.start());
    await _flush();
    expect(rig.session.phase, LessonPhase.playing);
    expect(rig.speaking.began, isEmpty);
    expect(rig.player.plays.single.id, 'context-voice');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'prompt-voice');
    expect(rig.speaking.began, isEmpty);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.began.single, (step: 'response', early: false));
    rig.session.navigateCourse(-1);
    await _flush();
    expect(rig.player.plays.last.id, 'context-voice');
    expect(rig.session.boardState.board.value['prompt'], '轮到你回应');
  });

  test('a completed guest reply gets brief praise before the next question without replaying the reply', () async {
    final rig = _dialogueHandoffRig();
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(passed: true, replyKey: 'guest-reply'),
    );
    await _flush();
    expect(rig.player.plays.single.id, 'guest-says-pat');
    expect(rig.speaking.active.value, isFalse);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'correct-feedback');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'clerk-asks-name');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'invite-name-report');
    expect(rig.speaking.began.map((turn) => turn.step), ['s33']);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.map((play) => play.id), [
      'guest-says-pat',
      'correct-feedback',
      'clerk-asks-name',
      'invite-name-report',
    ]);
    expect(rig.speaking.began.last.step, 's37');
    expect(rig.session.phase, LessonPhase.waiting);
  });

  for (final route in ['skipped', 'deferred', 'interrupted']) {
    test('the clerk turn plays the missing guest reply when $route', () async {
      final rig = _dialogueHandoffRig();
      addTearDown(rig.dispose);
      await rig.session.start();
      _Play? interrupted;
      if (route == 'deferred') {
        rig.speaking.answer(
          const SpeakingResult(passed: false, confirmed: true, deferred: true),
        );
        await _flush();
        expect(rig.player.plays.single.id, 'deferred-feedback');
        expect(rig.session.deferred, {'s33'});
        rig.player.plays.last.finish();
      } else {
        if (route == 'interrupted') {
          rig.speaking.answer(
            const SpeakingResult(passed: true, replyKey: 'guest-reply'),
          );
          await _flush();
          interrupted = rig.player.plays.single;
          expect(interrupted.id, 'guest-says-pat');
        }
        rig.session.navigateCourse(1);
      }
      await _flush();
      expect(rig.session.currentStep['id'], 's37');
      final leadIn = rig.player.plays.last;
      expect(leadIn.id, 'guest-says-pat');
      expect(leadIn.from, 0);
      expect(leadIn, isNot(same(interrupted)));
      interrupted?.finish();
      await _flush();
      expect(rig.player.plays.last, same(leadIn));
      expect(rig.speaking.active.value, isFalse);
      leadIn.finish();
      await _flush();
      expect(rig.player.plays.last.id, 'clerk-asks-name');
      rig.player.plays.last.finish();
      await _flush();
      expect(rig.player.plays.last.id, 'invite-name-report');
      expect(rig.speaking.began.map((turn) => turn.step), ['s33']);
      rig.player.plays.last.finish();
      await _flush();
      expect(rig.speaking.began.last.step, 's37');
      expect(rig.session.phase, LessonPhase.waiting);
    });
  }

  test(
    'open turn never opens early capture while preceding narration is playing',
    () async {
      final rig = _Rig([_audio('intro'), _practice('open', 'open')]);
      addTearDown(rig.dispose);
      unawaited(rig.session.start());
      await _flush();
      expect(rig.speaking.began, isEmpty);
      rig.player.plays.single.finish();
      await _flush();
      expect(rig.speaking.began.single, (step: 'open', early: false));
    },
  );
  test('nickname and ordinary-turn state commit only when the current audio actually starts', () async {
    final leo = LeoClassroomAddress(trialMode: true);
    final rig = _Rig(
      [_audio('demo'), _practice('turn')],
      addresses: {
        'opening': [_audio('named-opening')],
      },
      nickname: '莉莉',
      leoAddress: leo,
    );
    addTearDown(rig.dispose);
    rig.player.autoStart = false;
    unawaited(rig.session.start());
    await _flush();
    final opening = rig.player.plays.single;
    expect(opening.id, 'named-opening');
    expect(leo.canAddress('莉莉', 'trial-pen', LeoMoment.closing), isTrue);
    rig.session.pauseForOverlay(reason: 'settings');
    rig.player.onClipStarted!(opening.step);
    expect(leo.canAddress('莉莉', 'trial-pen', LeoMoment.closing), isTrue);
    rig.session.resumeFromOverlay(reason: 'settings');
    await _flush();
    final resumed = rig.player.plays.last;
    rig.player.onClipStarted!(resumed.step);
    expect(leo.canAddress('莉莉', 'trial-pen', LeoMoment.closing), isFalse);
    resumed.finish();
    await _flush();
    final demo = rig.player.plays.last;
    expect(demo.id, 'demo');
    // A scheduled but unheard ordinary turn does not unlock another nickname.
    expect(leo.canAddress('莉莉', 'trial-pen', LeoMoment.closing), isFalse);
    rig.player.onClipStarted!(demo.step);
    expect(leo.canAddress('莉莉', 'trial-pen', LeoMoment.closing), isTrue);
  });

  test(
    'navigation ignores a late nickname start from the retired clip',
    () async {
      final leo = LeoClassroomAddress(trialMode: true);
      final rig = _Rig(
        [_audio('demo'), _practice('turn')],
        addresses: {
          'opening': [_audio('named-opening')],
        },
        nickname: '莉莉',
        leoAddress: leo,
      );
      addTearDown(rig.dispose);
      rig.player.autoStart = false;
      unawaited(rig.session.start());
      await _flush();
      final retired = rig.player.plays.single;
      rig.session.navigateCourse(1);
      await _flush();
      rig.player.onClipStarted!(retired.step);
      expect(rig.session.stepIndex, 1);
      expect(rig.session.phase, LessonPhase.waiting);
      expect(leo.canAddress('莉莉', 'trial-pen', LeoMoment.closing), isTrue);
    },
  );

  test('named praise may play on the first pass and successive rounds, with ordinary praise between adjacent named clips', () async {
    final rig = _Rig(
      [
        _audio('demo-one'),
        _practice('one'),
        _practice('two'),
        _audio('demo-three'),
        _practice('three'),
        _audio('review'),
      ],
      feedback: {
        'correct': [_audio('ordinary-correct')],
        'unclear': [_audio('retry-guide')],
      },
      nickname: '莉莉',
    );
    addTearDown(rig.dispose);
    final ready = Completer<Map<String, dynamic>?>();
    final start = rig.session.start(addressPreparation: ready.future);
    await _flush();
    expect(rig.player.plays, isEmpty);
    expect(rig.speaking.began, isEmpty);
    ready.complete({
      'clips': {
        for (final moment in ['opening', 'correct', 'closing'])
          moment: [_audio('named-$moment')],
      },
    });
    await _flush();
    Future<void> finish(String id) async {
      expect(rig.player.plays.last.id, id);
      rig.player.plays.last.finish();
      await _flush();
    }

    const correct = SpeakingResult(passed: true, confirmed: true);
    await finish('named-opening');
    await finish('demo-one');
    await start;
    rig.speaking.answer(correct);
    await _flush();
    await finish('named-correct');
    rig.speaking.answer(correct);
    await _flush();
    await finish('ordinary-correct');
    await finish('demo-three');
    rig.speaking.answer(const SpeakingResult(passed: false, confirmed: true));
    await _flush();
    await finish('retry-guide');
    rig.speaking.answer(correct);
    await _flush();
    await finish('named-correct');
    await finish('review');
    await finish('named-closing');
    expect(rig.session.phase, LessonPhase.complete);
  });

  test('reaction belongs to the actual current feedback start and stale starts cannot animate a new step', () async {
    final rig = _sayCorrectionRig();
    addTearDown(rig.dispose);
    final commands = <Map<String, Object?>>[];
    rig.avatar.attach(commands.add);
    rig.avatar.ready = true;
    rig.player.autoStart = false;
    await rig.session.start();
    _markSayWrong(rig);
    await _flush();
    final guide = rig.player.plays.single;
    Iterable<Map<String, Object?>> retries() => commands.where(
      (value) => value['type'] == 'trial-react' && value['kind'] == 'retry',
    );
    expect(retries(), isEmpty);
    rig.player.onClipStarted!(guide.step);
    rig.player.onClipStarted!(guide.step);
    expect(retries(), hasLength(1));
    rig.session.navigateCourse(1);
    await _flush();
    rig.player.onClipStarted!(guide.step);
    expect(retries(), hasLength(1));
    expect(
      commands.lastWhere((value) => value['type'] == 'trial-react')['kind'],
      'neutral',
    );
  });

  test('lesson version is derived from verified published bytes rather than a self-declared JSON field', () async {
    final bytes = utf8.encode(
      jsonEncode({
        'schema': 'snow-speaks.step-lesson/1',
        'id': 'trial-hash',
        'packageVersion': 'untrusted-self-declared-version',
        'steps': [
          {
            'id': 'demo',
            'board': {'en': 'pen'},
          },
        ],
      }),
    );
    final hash = sha256.convert(bytes).toString();
    final api = AuthApi(
      origin: Uri.parse('https://example.test'),
      client: MockClient((_) async => http.Response.bytes(bytes, 200)),
    );
    addTearDown(api.dispose);
    final lesson = await LessonSession.load(
      api,
      Uri.parse('https://example.test/lesson.json'),
      hash: hash,
    );
    expect(lesson['packageVersion'], hash);
    await expectLater(
      LessonSession.load(
        api,
        Uri.parse('https://example.test/lesson.json'),
        hash:
            'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
      ),
      throwsStateError,
    );
  });

  const longReview =
      '莉莉，今天你把 2 pens 放进借笔的对话里，还愿意停下来听清楚，再开口说出自己的需要。下次可以把 Thank you. 也接在后面，等对方递笔时再自然说出来。平时想借纸或借橡皮，也可以先用这句开头试一次，把要借的东西换成手边的东西。';
  for (final sample in [
    (
      name: 'a long review with a teaching number',
      text: '  $longReview  ',
      source: 'llm',
      accepted: true,
    ),
    (
      name: 'score wording in an otherwise valid review',
      text: '你的得分是 90 分。$longReview',
      source: 'llm',
      accepted: false,
    ),
    (
      name: 'a concise AI review without a character floor',
      text: '这次练过了借笔。下次试着对同学说一遍。',
      source: 'llm',
      accepted: true,
    ),
    (
      name: 'a review over the limit',
      text: '${longReview * 4}请再说一遍。',
      source: 'llm',
      accepted: false,
    ),
    (
      name: 'generic practice filler',
      text: '$longReview 下次对着镜子多听、多读。',
      source: 'llm',
      accepted: false,
    ),
    (
      name: 'a longer fallback',
      text: longReview,
      source: 'deterministic',
      accepted: true,
    ),
    (
      name: 'a legacy no-evidence fallback',
      text: '本课还没有已确认的作答记录。可以再选这节课练习。',
      source: 'deterministic',
      accepted: true,
    ),
  ]) {
    test(
      'review display ${sample.accepted ? 'accepts' : 'rejects'} ${sample.name}',
      () async {
        final rig = _Rig(
          [_practice('turn')],
          client: MockClient(
            (_) async => http.Response.bytes(
              utf8.encode(
                jsonEncode({'review': sample.text, 'source': sample.source}),
              ),
              200,
            ),
          ),
        );
        addTearDown(rig.dispose);
        await rig.session.start();
        rig.session.navigateCourse(1);
        await _flush();
        expect(
          rig.session.lessonReview.value,
          sample.accepted ? sample.text.trim() : startsWith('这次'),
        );
      },
    );
  }

  test('board notification before capture cannot accept a verdict; waiting accepts exactly once', () async {
    final rig = _Rig([_audio('demo'), _practice('turn'), _audio('after')]);
    addTearDown(rig.dispose);
    unawaited(rig.session.start());
    await _flush();
    var injected = false;
    rig.session.boardState.board.addListener(() {
      if (injected || rig.session.stepIndex != 1) return;
      injected = true;
      expect(rig.session.phase, LessonPhase.playing);
      rig.speaking.answer(
        const SpeakingResult(
          passed: true,
          confirmed: true,
          lessonId: 'trial-pen',
          stepId: 'turn',
          attemptId: 'same-beat',
          replyKey: 'ok',
        ),
      );
    });
    rig.player.plays.first.finish();
    await _flush();
    expect(injected, isTrue);
    expect(rig.session.stepIndex, 1);
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.session.passed, isEmpty);
    expect(rig.speaking.began.single, (step: 'turn', early: false));
    rig.speaking.answer(
      const SpeakingResult(
        passed: true,
        confirmed: true,
        lessonId: 'trial-pen',
        stepId: 'turn',
        attemptId: 'same-beat',
        replyKey: 'ok',
      ),
    );
    await _flush();
    expect(rig.session.passed, {'turn'});
    expect(rig.session.phase, LessonPhase.feedback);
    expect(rig.player.plays.last.id, 'reply-ok');
    rig.speaking.answer(
      const SpeakingResult(
        passed: true,
        confirmed: true,
        lessonId: 'trial-pen',
        stepId: 'turn',
        attemptId: 'same-beat',
        replyKey: 'ok',
      ),
    );
    await _flush();
    expect(rig.player.plays.where((x) => x.id == 'reply-ok'), hasLength(1));
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.stepIndex, 2);
  });

  for (var stage = 0; stage < 3; stage++) {
    test(
      'correction substage $stage resumes its exact clip after every pause reason releases',
      () async {
        final rig = _sayCorrectionRig();
        addTearDown(rig.dispose);
        await rig.session.start();
        rig.speaking.answer(
          const SpeakingResult(
            passed: false,
            confirmed: true,
            words: [
              {'word': 'say', 'position': 0, 'status': 'wrong'},
            ],
          ),
        );
        await _flush();
        for (var i = 0; i < stage; i++) {
          rig.player.plays.last.finish();
          await _flush();
        }
        final interrupted = rig.player.plays.last;
        final count = rig.player.plays.length;
        rig.player.seconds = .18;
        rig.session.pauseForOverlay(reason: 'settings');
        rig.session.pauseForOverlay(reason: 'portrait');
        rig.session.resumeFromOverlay(reason: 'settings');
        await _flush();
        expect(rig.player.plays.length, count);
        expect(rig.session.phase, LessonPhase.paused);
        rig.session.resumeFromOverlay(reason: 'portrait');
        await _flush();
        final resumed = rig.player.plays.last;
        expect(resumed.id, interrupted.id);
        expect(resumed.from, .18);
        interrupted.finish();
        await _flush();
        expect(rig.player.plays.length, count + 1);
        resumed.finish();
        await _flush();
        for (var i = stage + 1; i < 3; i++) {
          rig.player.plays.last.finish();
          await _flush();
        }
        expect(rig.session.phase, LessonPhase.waiting);
        expect(rig.speaking.resumeAttempts, hasLength(1));
        expect(rig.speaking.began, hasLength(1));
      },
    );
  }

  test('a verdict under settings is kept and feedback resumes without reopening a passed question', () async {
    final rig = _Rig(
      [_practice('turn'), _audio('after')],
      feedback: {
        'correct': [_audio('good')],
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.session.pauseForOverlay(reason: 'settings');
    rig.speaking.answer(
      const SpeakingResult(
        passed: true,
        confirmed: true,
        lessonId: 'trial-pen',
        stepId: 'turn',
        attemptId: 'held-verdict',
      ),
    );
    await _flush();
    expect(rig.session.passed, isEmpty);
    rig.session.resumeFromOverlay(reason: 'settings');
    await _flush();
    expect(rig.session.passed, {'turn'});
    expect(rig.player.plays.last.id, 'good');
    rig.player.seconds = .12;
    rig.session.pauseForOverlay(reason: 'preview');
    rig.session.resumeFromOverlay(reason: 'preview');
    await _flush();
    expect(rig.player.plays.last.id, 'good');
    expect(rig.player.plays.last.from, .12);
    expect(rig.speaking.began, hasLength(1));
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.stepIndex, 1);
    expect(rig.player.plays.last.id, 'after');
  });

  test('missing isolated word keeps the full target and missing full target fails visibly', () async {
    final turn = _practice('turn');
    turn['practice']['target'] = 'Thank you.';
    final rig = _Rig(
      [turn],
      extraReplays: {'Thank you.': _audio('complete-thanks')},
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        words: [
          {'word': 'thank', 'position': 0, 'status': 'wrong'},
        ],
      ),
    );
    await _flush();
    expect(rig.player.plays.single.id, 'complete-thanks');
    rig.player.plays.single.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    final broken = _Rig([turn]);
    addTearDown(broken.dispose);
    await broken.session.start();
    broken.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        words: [
          {'word': 'thank', 'position': 0, 'status': 'wrong'},
        ],
      ),
    );
    await _flush();
    expect(broken.session.phase, LessonPhase.failed);
    expect(broken.session.failure, contains('完整示范'));
    expect(broken.speaking.resumeAttempts, isEmpty);
  });
  test('unconfirmed retry cannot fabricate or upload first-pass or error claims into review', () async {
    Map? submitted;
    final rig = _Rig(
      [_practice('turn')],
      feedback: {
        'unclear': [_audio('uncertain')],
        'correct': [_audio('good')],
      },
      client: MockClient((request) async {
        submitted = jsonDecode(request.body) as Map;
        return http.Response('{}', 200);
      }),
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: false,
        transcript: 'A pen, please.',
        hint: '这次暂时没确认，再说一次。',
      ),
    );
    await _flush();
    rig.player.plays.last.finish();
    await _flush();
    rig.speaking.answer(
      const SpeakingResult(
        passed: true,
        confirmed: true,
        transcript: 'A pen, please.',
      ),
    );
    await _flush();
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.complete);
    expect(submitted, {
      'protocol': 2,
      'lessonId': 'trial-pen',
      'lessonVersion': _trialVersion,
      'sessionId': _trialServerSession,
    });
  });
  test('failed optional single-word clip falls back to the explicit complete demonstration', () async {
    final turn = _practice('turn');
    turn['practice']['target'] = 'Pen.';
    turn['practice']['demoClipId'] = 'complete-pen';
    final rig = _Rig([
      turn,
      {
        ..._audio('complete-pen'),
        'audio': {'sha256': 'complete-pen-audio'},
      },
    ]);
    addTearDown(rig.dispose);
    rig.player.failingIds.add('replay-pen');
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        words: [
          {'word': 'pen', 'position': 0, 'status': 'wrong'},
        ],
      ),
    );
    await _flush();
    expect(rig.player.plays.map((clip) => clip.id), [
      'replay-pen',
      'complete-pen',
    ]);
    expect(rig.speaking.resumed, isEmpty);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.resumed, hasLength(1));
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  test('red say plays explicit word guide, complete word, then the complete Say again expression before restoring capture', () async {
    final rig = _sayCorrectionRig();
    addTearDown(rig.dispose);
    await rig.session.start();
    final board = Map<String, dynamic>.from(rig.session.boardState.board.value);
    _markSayWrong(rig);
    await _flush();
    expect(rig.player.plays.single.id, 'explicit-word-guide');
    expect(rig.speaking.active.value, isFalse);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'isolated-say');
    expect(rig.player.plays.last.step['board'], board);
    expect(rig.speaking.resumed, isEmpty);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'whole-say-again');
    expect(rig.player.plays.last.step['board'], board);
    expect(rig.player.plays.last.step['focusTimeline'][1], [.62, 'again', 0]);
    expect(rig.session.phase, LessonPhase.feedback);
    expect(rig.speaking.resumed, isEmpty);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.player.plays.map((play) => play.id), [
      'explicit-word-guide',
      'isolated-say',
      'whole-say-again',
    ]);
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.resumed, rig.speaking.suspended);
    expect(rig.speaking.began.length, 1);
    expect(rig.session.passed, isEmpty);
  });

  test(
    'single-word Say does not replay the word twice after its guide',
    () async {
      final rig = _sayCorrectionRig(singleWord: true);
      addTearDown(rig.dispose);
      await rig.session.start();
      _markSayWrong(rig);
      await _flush();
      rig.player.plays.last.finish();
      await _flush();
      rig.player.plays.last.finish();
      await _flush();
      expect(rig.player.plays.map((play) => play.id), [
        'explicit-word-guide',
        'isolated-say',
      ]);
      expect(rig.session.phase, LessonPhase.waiting);
      expect(rig.speaking.resumed.length, 1);
    },
  );

  test('a complete correction keeps its feedback state until microphone and socket recovery is ready', () async {
    final rig = _sayCorrectionRig();
    addTearDown(rig.dispose);
    rig.speaking.resumeBarrier = Completer<void>();
    await rig.session.start();
    _markSayWrong(rig);
    await _flush();
    for (var i = 0; i < 3; i++) {
      rig.player.plays.last.finish();
      await _flush();
    }
    expect(rig.session.phase, LessonPhase.feedback);
    expect(rig.speaking.active.value, isFalse);
    expect(rig.speaking.resumed, isEmpty);
    rig.speaking.resumeBarrier!.complete();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.active.value, isTrue);
  });

  test('exhausted recovery after correction is visible as a network failure instead of a dead answer window', () async {
    final rig = _sayCorrectionRig();
    addTearDown(rig.dispose);
    rig.speaking.resumeFailure = '实时连接暂时未能恢复，请重试';
    await rig.session.start();
    _markSayWrong(rig);
    await _flush();
    for (var i = 0; i < 3; i++) {
      rig.player.plays.last.finish();
      await _flush();
    }
    expect(rig.session.phase, LessonPhase.failed);
    expect(rig.session.failure, '实时连接暂时未能恢复，请重试');
    expect(rig.speaking.active.value, isFalse);
    expect(rig.session.failure, isNot(contains('允许麦克风')));
  });

  test('navigation while correction capture is reconnecting cannot restore the old answer state', () async {
    final rig = _sayCorrectionRig();
    addTearDown(rig.dispose);
    rig.speaking.resumeBarrier = Completer<void>();
    await rig.session.start();
    _markSayWrong(rig);
    await _flush();
    for (var i = 0; i < 3; i++) {
      rig.player.plays.last.finish();
      await _flush();
    }
    rig.session.navigateCourse(1);
    await _flush();
    rig.speaking.resumeBarrier!.complete();
    await _flush();
    expect(rig.session.stepIndex, 1);
    expect(rig.session.phase, LessonPhase.playing);
    expect(rig.speaking.resumed, isEmpty);
  });

  for (final stage in ['guide', 'word', 'sentence'].indexed) {
    test(
      'navigation during Say ${stage.$2} stops the remaining correction chain and never resumes old capture',
      () async {
        final rig = _sayCorrectionRig();
        addTearDown(rig.dispose);
        await rig.session.start();
        _markSayWrong(rig);
        await _flush();
        for (var completed = 0; completed < stage.$1; completed++) {
          rig.player.plays.last.finish();
          await _flush();
        }
        final pending = rig.player.plays.last;
        rig.session.navigateCourse(1);
        await _flush();
        expect(rig.player.plays.last.id, 'after-say');
        final count = rig.player.plays.length;
        pending.finish();
        await _flush();
        expect(rig.player.plays.length, count);
        expect(rig.session.stepIndex, 1);
        expect(rig.session.phase, LessonPhase.playing);
        expect(rig.speaking.resumeAttempts, isEmpty);
      },
    );
  }

  test('a standalone wrong word speaks its cached guide then the cached word before capture resumes', () async {
    final turn = _practice('turn');
    turn['practice']['target'] = 'Pen.';
    final rig = _Rig(
      [turn],
      feedback: {
        'wordCorrection': [_audio('guide')],
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        words: [
          {'word': 'pen', 'status': 'wrong', 'position': 0},
        ],
      ),
    );
    await _flush();
    expect(rig.player.plays.single.id, 'guide');
    expect(rig.speaking.active.value, isFalse);
    rig.player.plays.single.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'replay-pen');
    expect(rig.speaking.resumed, isEmpty);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.resumed.length, 1);
    expect(rig.speaking.began.length, 1);
    expect(rig.session.passed, isEmpty);
  });

  test('a newly packaged thank word is followed by its complete expression while the sentence remains on the board', () async {
    final target = _practice('thanks');
    target['practice']['target'] = 'Thank you.';
    target['board'] = {'en': 'Thank you.', 'zh': '谢谢。'};
    final rig = _Rig(
      [target],
      feedback: {
        'wordCorrection': [_audio('guide')],
      },
      extraReplays: {
        'thank': {
          ..._audio('isolated-thank'),
          'focusTimeline': [
            [.05, 'thank', 0],
            [.4, '', null],
          ],
        },
        'thank you.': _audio('whole-thank-you'),
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        words: [
          {'word': 'thank', 'status': 'wrong', 'position': 0},
        ],
      ),
    );
    await _flush();
    rig.player.plays.last.finish();
    await _flush();
    final word = rig.player.plays.last;
    expect(word.id, 'isolated-thank');
    expect(word.step['board']['en'], 'Thank you.');
    expect(word.step['focusTimeline'][0], [.05, 'thank', 0]);
    word.finish();
    await _flush();
    expect(rig.player.plays.last.id, 'whole-thank-you');
    expect(rig.player.plays.last.step['board']['en'], 'Thank you.');
    expect(rig.speaking.resumed, isEmpty);
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
  });

  test('unclear speech rotates cached voices and always restores this same answer window', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedback: {
        'unclear': [for (var i = 0; i < 6; i++) _audio('unclear-$i')],
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    for (var i = 0; i < 12; i++) {
      rig.speaking.answer(const SpeakingResult(passed: false));
      await _flush();
      expect(rig.session.phase, LessonPhase.feedback);
      rig.player.plays.last.finish();
      await _flush();
      expect(rig.session.phase, LessonPhase.waiting);
    }
    final ids = rig.player.plays.map((play) => play.id).toList();
    expect(ids.take(6).toSet().length, 6);
    for (var i = 1; i < ids.length; i++) expect(ids[i], isNot(ids[i - 1]));
    expect(rig.speaking.began.length, 1);
    expect(rig.session.stepIndex, 0);
  });

  test('a clear complete target with uncertain grading uses a neutral voice instead of blaming microphone or missing words', () async {
    final rig = _Rig(
      [_practice('turn')],
      feedback: {
        'uncertain': [_audio('neutral-wait')],
        'unclear': [_audio('move-closer')],
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(passed: false, transcript: 'Um, a pen, please.'),
    );
    await _flush();
    expect(rig.player.plays.single.id, 'neutral-wait');
    rig.player.plays.single.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.session.passed, isEmpty);
    expect(rig.session.deferred, isEmpty);
  });

  test('an open retry plays the task authored hint instead of a generic silent failure', () async {
    final practice = _practice('turn', 'open');
    practice['practice']['feedbackKey'] = 'pen';
    final rig = _Rig(
      [practice],
      feedback: {
        'openHints': {'pen': _audio('borrow-hint')},
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        transcript: 'Good morning.',
      ),
    );
    await _flush();
    expect(rig.player.plays.single.id, 'borrow-hint');
    rig.player.plays.single.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.session.passed, isEmpty);
  });

  test('summary enters immediately and review references the server session without uploading client performance claims', () async {
    final pending = Completer<http.Response>(),
        requests = <Map<String, dynamic>>[];
    final rig = _Rig(
      [_practice('turn', 'open')],
      feedback: {
        'correct': [_audio('good')],
      },
      client: MockClient((request) {
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        return pending.future;
      }),
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(
      const SpeakingResult(
        passed: true,
        confirmed: true,
        transcript: 'Can I have a pen, please?',
      ),
    );
    await _flush();
    expect(rig.player.plays.single.id, 'good');
    rig.player.plays.single.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.complete);
    expect(rig.session.lessonReview.value, isEmpty);
    expect(requests.single, {
      'protocol': 2,
      'lessonId': 'trial-pen',
      'lessonVersion': _trialVersion,
      'sessionId': _trialServerSession,
    });
    rig.session.navigateCourse(1);
    const review = longReview;
    final reviewReady = Completer<void>();
    rig.session.lessonReview.addListener(() {
      if (rig.session.lessonReview.value.isNotEmpty &&
          !reviewReady.isCompleted) {
        reviewReady.complete();
      }
    });
    pending.complete(
      http.Response.bytes(
        utf8.encode(jsonEncode({'review': review})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await reviewReady.future.timeout(const Duration(seconds: 1));
    expect(rig.session.lessonReview.value, review);
    expect(rig.session.reviewPage, 1);
  });

  testWidgets(
    'capture stays released from the answer window immediately and closes after the summary frame',
    (tester) async {
      final rig = _Rig([_practice('turn')]);
      addTearDown(rig.dispose);
      await rig.session.start();
      rig.session.navigateCourse(1);
      expect(rig.session.phase, LessonPhase.complete);
      expect(rig.speaking.active.value, isFalse);
      expect(rig.speaking.captureReleases, 0);
      await tester.pump();
      expect(rig.speaking.captureReleases, 1);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  test('confirmed open failures progress through hint, reference, then full cached demo', () async {
    final turn = _practice('turn', 'open');
    (turn['practice'] as Map<String, dynamic>).addAll({'demoClipId': 'model'});
    final bank =
        TrialFeedbackBank(
            RemoteStepAssetReader(Uri.parse('https://example.test/assets/')),
          )
          ..deck = TrialFeedbackDeck({
            'openFirstRetry': [_audio('public-first-guide')],
            'openReference': [_audio('reference')],
            'openDemo': [_audio('demo-guide')],
            'deferred': [_audio('deferred')],
          });
    addTearDown(() {
      bank.dispose();
      bank.reader.dispose();
    });
    final rig = _Rig(
      [turn, _practice('next')],
      feedbackBank: bank,
      extraReplays: {'model': _audio('full-model')},
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    rig.speaking.answer(const SpeakingResult(passed: false));
    expect(rig.player.plays, isEmpty);
    for (final expected in ['public-first-guide', 'reference', 'demo-guide']) {
      rig.speaking.answer(const SpeakingResult(passed: false, confirmed: true));
      await _flush();
      expect(rig.session.phase, LessonPhase.feedback);
      expect(rig.speaking.active.value, isFalse);
      expect(rig.speaking.modelAnswer.value, 'A pen, please.');
      expect(rig.player.plays.last.id, expected);
      rig.player.plays.last.finish();
      await _flush();
      if (expected == 'demo-guide') {
        expect(rig.player.plays.last.id, 'full-model');
        expect(rig.speaking.active.value, isFalse);
        rig.player.plays.last.finish();
        await _flush();
      }
      expect(rig.session.phase, LessonPhase.waiting);
      expect(rig.speaking.active.value, isTrue);
    }
    rig.speaking.answer(const SpeakingResult(passed: false, deferred: true));
    await _flush();
    expect(rig.player.plays.last.id, 'deferred');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.deferred, {'turn'});
    expect(rig.speaking.began.last.step, 'next');
  });

  for (final completesBeforeDeadline in [true, false]) {
    testWidgets(
      completesBeforeDeadline
          ? 'review accepts a response at 11999ms leaving server processing and return budget'
          : 'review begins typing fallback at the 12000ms overall deadline',
      (tester) async {
        final pending = Completer<http.Response>();
        final rig = _Rig(
          [_practice('turn', 'open')],
          feedback: {
            'correct': [_audio('good')],
          },
          client: MockClient((_) => pending.future),
        );
        addTearDown(rig.dispose);
        await rig.session.start();
        rig.speaking.answer(
          const SpeakingResult(
            passed: true,
            confirmed: true,
            transcript: 'A pen, please.',
          ),
        );
        await tester.pump();
        rig.player.plays.single.finish();
        await tester.pump();
        expect(rig.session.phase, LessonPhase.complete);
        expect(rig.session.lessonReview.value, isEmpty);
        await tester.pump(const Duration(milliseconds: 11999));
        expect(rig.session.lessonReview.value, isEmpty);
        if (!completesBeforeDeadline) {
          await tester.pump(const Duration(milliseconds: 1));
        }
        const review = longReview;
        pending.complete(
          http.Response.bytes(
            utf8.encode(jsonEncode({'review': review})),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(
          rig.session.lessonReview.value,
          completesBeforeDeadline ? review : startsWith('这次'),
        );
        expect(rig.session.phase, LessonPhase.complete);
        if (!completesBeforeDeadline) {
          await tester.pump(const Duration(seconds: 5));
        }
      },
    );
  }

  test(
    'late audio completion cannot advance past a newer navigation',
    () async {
      final rig = _Rig([_audio('demo1'), _audio('demo2'), _practice('turn')]);
      addTearDown(rig.dispose);
      unawaited(rig.session.start());
      await _flush();
      final old = rig.player.plays.single;
      rig.session.navigateCourse(1);
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.player.plays.last.id, 'demo2');
      old.finish();
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.session.phase, LessonPhase.playing);
      expect(rig.player.plays.length, 2);
      rig.player.plays.last.finish();
      await _flush();
      expect(rig.session.stepIndex, 2);
      expect(rig.session.phase, LessonPhase.waiting);
    },
  );

  test(
    'capture warmup finishes before media decoding and the first clip',
    () async {
      final rig = _Rig([_audio('demo'), _practice('turn')]);
      addTearDown(rig.dispose);
      final captureReady = rig.speaking.capturePreparationBarrier =
          Completer<void>();
      final mediaReady = rig.player.preparationBarrier = Completer<void>();
      unawaited(rig.session.start());
      await _flush();
      expect(rig.session.phase, LessonPhase.preparing);
      expect(rig.player.duplexRequests, 1);
      expect(rig.speaking.capturePreparations, 1);
      expect(rig.player.preparations, 0);
      expect(rig.player.plays, isEmpty);
      expect(rig.speaking.began, isEmpty);
      captureReady.complete();
      await _flush();
      expect(rig.player.preparations, 1);
      expect(rig.player.plays, isEmpty);
      expect(rig.speaking.began, isEmpty);
      mediaReady.complete();
      await _flush();
      expect(rig.player.prepared, isTrue);
      expect(rig.player.plays.single.id, 'demo');
      expect(rig.speaking.began, isEmpty);
      expect(rig.session.phase, LessonPhase.playing);
      rig.player.plays.single.finish();
      await _flush();
      expect(rig.speaking.began.single, (step: 'turn', early: false));
      expect(rig.session.phase, LessonPhase.waiting);
    },
  );

  test(
    'failed capture warmup preserves the teacher clip and answer turn',
    () async {
      final rig = _Rig([_audio('demo'), _practice('turn')]);
      addTearDown(rig.dispose);
      final captureReady = rig.speaking.capturePreparationBarrier =
          Completer<void>();
      final started = rig.session.start();
      await _flush();
      expect(rig.player.preparations, 0);
      captureReady.completeError(StateError('Isolated capture startup error'));
      await _flush();
      expect(rig.player.preparations, 1);
      expect(rig.player.plays.single.id, 'demo');
      expect(rig.speaking.began, isEmpty);
      rig.player.plays.single.finish();
      await started;
      expect(rig.speaking.began.single, (step: 'turn', early: false));
      expect(rig.session.phase, LessonPhase.waiting);
    },
  );

  test(
    'media preparation can be retried without warming capture again',
    () async {
      final rig = _Rig([_practice('turn')]);
      addTearDown(rig.dispose);
      final mediaReady = rig.player.preparationBarrier = Completer<void>();
      final started = rig.session.start();
      await _flush();
      mediaReady.completeError(StateError('Isolated media preparation error'));
      await started;
      expect(rig.session.phase, LessonPhase.failed);
      expect(rig.speaking.began, isEmpty);
      rig.player.preparationBarrier = null;
      rig.session.navigateCourse(1);
      await _flush();
      expect(rig.player.duplexRequests, 1);
      expect(rig.speaking.capturePreparations, 1);
      expect(rig.player.preparations, 2);
      expect(rig.speaking.began.single, (step: 'turn', early: false));
      expect(rig.session.phase, LessonPhase.waiting);
    },
  );

  test('duplex is established once before the named opening and retained through answer windows', () async {
    final rig = _Rig(
      [_audio('s01'), _practice('s02'), _practice('s03')],
      addresses: {
        'opening': [_audio('named-opening')],
      },
      nickname: '莉莉',
    );
    addTearDown(rig.dispose);
    final buffered = rig.player.preparationBarrier = Completer<void>();
    final start = rig.session.start();
    await _flush();
    expect(rig.player.duplexRequests, 1);
    expect(rig.speaking.capturePreparations, 1);
    expect(rig.player.plays, isEmpty);
    buffered.complete();
    await _flush();
    expect(rig.player.plays.single.id, 'named-opening');
    expect(rig.speaking.began, isEmpty);
    rig.player.plays.single.finish();
    await _flush();
    expect(rig.player.plays.last.id, 's01');
    expect(rig.speaking.began, isEmpty);
    rig.player.plays.last.finish();
    await start;
    expect(rig.speaking.began.single.step, 's02');
    rig.session.pauseForOverlay();
    rig.session.resumeFromOverlay();
    await _flush();
    rig.session.navigateCourse(1);
    await _flush();
    expect(rig.speaking.began.last.step, 's03');
    expect(rig.player.duplexRequests, 1);
    expect(rig.speaking.capturePreparations, 1);
  });

  test('rapid navigation shares serial preparation after the old audio owner releases', () async {
    final rig = _Rig([_audio('s01'), _practice('s02')]);
    addTearDown(rig.dispose);
    final oldRelease = Completer<void>();
    final captureReady = rig.speaking.capturePreparationBarrier =
        Completer<void>();
    final mediaReady = rig.player.preparationBarrier = Completer<void>();
    final start = rig.session.start(afterRelease: oldRelease.future);
    rig.session.navigateCourse(1);
    await _flush();
    expect(rig.player.duplexRequests, 0);
    expect(rig.speaking.capturePreparations, 0);
    expect(rig.player.preparations, 0);
    expect(rig.speaking.began, isEmpty);
    oldRelease.complete();
    await start;
    await _flush();
    expect(rig.player.duplexRequests, 1);
    expect(rig.speaking.capturePreparations, 1);
    expect(rig.player.preparations, 0);
    rig.session.navigateCourse(-1);
    await _flush();
    expect(rig.player.preparations, 0);
    captureReady.complete();
    await _flush();
    expect(rig.player.preparations, 1);
    rig.session.navigateCourse(1);
    await _flush();
    expect(rig.player.preparations, 1);
    expect(rig.player.plays, isEmpty);
    expect(rig.speaking.began, isEmpty);
    mediaReady.complete();
    await _flush();
    expect(rig.player.duplexRequests, 1);
    expect(rig.speaking.capturePreparations, 1);
    expect(rig.player.preparations, 1);
    expect(rig.player.plays, isEmpty);
    expect(rig.speaking.began.single.step, 's02');
  });

  test('teacher demo cannot open capture or accept its own echo; normal completion opens the answer', () async {
    final rig = _Rig([_audio('demo'), _practice('turn'), _audio('next-demo')]);
    addTearDown(rig.dispose);
    unawaited(rig.session.start());
    await _flush();
    final demo = rig.player.plays.single;
    expect(rig.speaking.began, isEmpty);
    expect(rig.speaking.active.value, isFalse);
    rig.speaking.answer(
      const SpeakingResult(
        passed: true,
        confirmed: true,
        early: true,
        lessonId: 'trial-pen',
        stepId: 'turn',
        attemptId: 'echo',
        replyKey: 'ok',
      ),
    );
    await _flush();
    expect(rig.session.phase, LessonPhase.playing);
    expect(rig.session.stepIndex, 0);
    expect(rig.session.passed, isEmpty);
    expect(rig.player.plays, [demo]);
    expect(demo.completed.isCompleted, isFalse);
    demo.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.began.single, (step: 'turn', early: false));
    expect(rig.speaking.active.value, isTrue);
    rig.speaking.answer(
      const SpeakingResult(
        passed: true,
        confirmed: true,
        lessonId: 'trial-pen',
        stepId: 'turn',
        attemptId: 'learner',
        replyKey: 'ok',
      ),
    );
    await _flush();
    expect(rig.session.passed, {'turn'});
    expect(rig.player.plays.last.id, 'reply-ok');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.stepIndex, 2);
    expect(rig.player.plays.last.id, 'next-demo');
  });

  test('both correct and incorrect late verdicts during demo leave the answer window untouched', () async {
    final rig = _Rig([_audio('demo'), _practice('turn')]);
    addTearDown(rig.dispose);
    unawaited(rig.session.start());
    await _flush();
    for (final passed in [false, true]) {
      rig.speaking.answer(SpeakingResult(passed: passed, confirmed: true));
    }
    expect(rig.speaking.began, isEmpty);
    expect(rig.session.passed, isEmpty);
    expect(rig.session.deferred, isEmpty);
    expect(rig.session.skipped, isEmpty);
    rig.player.plays.single.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.session.stepIndex, 1);
    expect(rig.speaking.began.single, (step: 'turn', early: false));
  });

  test(
    'overlay pause resumes the same step at its held audio position',
    () async {
      final rig = _Rig([_audio('demo1'), _audio('demo2')]);
      addTearDown(rig.dispose);
      unawaited(rig.session.start());
      await _flush();
      rig.player.seconds = 1.75;
      rig.session.pauseForOverlay();
      expect(rig.session.phase, LessonPhase.paused);
      expect(rig.speaking.pauses, 1);
      rig.session.resumeFromOverlay();
      await _flush();
      expect(rig.session.stepIndex, 0);
      expect(rig.player.plays.last.id, 'demo1');
      expect(rig.player.plays.last.from, 1.75);
      rig.player.plays.first.finish();
      await _flush();
      expect(rig.session.stepIndex, 0);
      expect(rig.session.phase, LessonPhase.playing);
    },
  );

  test('disposed lesson ignores a late judgement while the new lesson remains untouched', () async {
    final old = _Rig([_practice('old-turn')]),
        next = _Rig([_practice('new-turn')]);
    addTearDown(old.dispose);
    addTearDown(next.dispose);
    await old.session.start();
    await next.session.start();
    final lateAnswer = old.speaking.answer;
    old.closeSession();
    lateAnswer(
      const SpeakingResult(passed: true, confirmed: true, replyKey: 'ok'),
    );
    await _flush();
    expect(old.session.passed, isEmpty);
    expect(old.player.plays, isEmpty);
    expect(next.session.passed, isEmpty);
    expect(next.session.stepIndex, 0);
    expect(next.session.phase, LessonPhase.waiting);
  });

  test('complete summary counts real follow, supported, transfer, deferred and skipped evidence', () async {
    final rig = _Rig([
      _practice('follow'),
      _practice('supported', 'open'),
      _practice('transfer', 'open'),
      _practice('deferred'),
      _practice('skipped'),
      _audio('end'),
    ]);
    addTearDown(rig.dispose);
    await rig.session.start();
    for (final answer in [
      const SpeakingResult(passed: true, confirmed: true, replyKey: 'ok'),
      const SpeakingResult(
        passed: true,
        confirmed: true,
        supported: true,
        replyKey: 'ok',
      ),
      const SpeakingResult(passed: true, confirmed: true, replyKey: 'ok'),
      const SpeakingResult(passed: false, deferred: true, replyKey: 'ok'),
    ]) {
      rig.speaking.answer(answer);
      await _flush();
      expect(rig.player.plays.last.id, 'reply-ok');
      rig.player.plays.last.finish();
      await _flush();
    }
    expect(rig.session.currentStep['id'], 'skipped');
    rig.session.navigateCourse(1);
    await _flush();
    expect(rig.player.plays.last.id, 'end');
    rig.player.plays.last.finish();
    await _flush();
    expect(rig.session.phase, LessonPhase.complete);
    final summary = rig.session.teachingCard!['learningSummary'] as Map;
    expect(summary['counts'], {'follow': 1, 'supported': 1, 'transfer': 1});
    expect(summary['sentences'], ['A pen, please.']);
    expect(summary['review'], ['A pen, please.']);
    expect(summary['skipped'], 1);
    expect(rig.session.passed, {'follow', 'supported', 'transfer'});
    expect(rig.session.deferred, {'deferred'});
    expect(rig.session.skipped, {'skipped'});
    expect(rig.session.courseReviewWords, ['pen']);
    expect(rig.session.reviewIpa('pen'), '/pen/');
    rig.session.navigateCourse(1);
    expect(rig.session.reviewPage, 1);
    rig.session.navigateCourse(-1);
    expect(rig.session.reviewPage, 0);
  });

  test('confirmed single-word error replays the cached word once and resumes the same practice', () async {
    final turn = _practice('turn');
    turn['practice']['target'] = 'Pen.';
    final rig = _Rig([turn, _audio('next')]);
    addTearDown(rig.dispose);
    await rig.session.start();
    final begins = rig.speaking.began.length;
    final cancellations = rig.speaking.cancellations;
    final board = Map<String, dynamic>.from(rig.session.boardState.board.value);
    expect(rig.player.cached.single['id'], 'replay-pen');
    rig.speaking.answer(
      const SpeakingResult(
        passed: false,
        confirmed: true,
        hint: '先听一遍，再试一次。',
        words: [
          {'word': 'pen', 'status': 'wrong', 'position': 0},
        ],
      ),
    );
    await _flush();
    expect(rig.session.phase, LessonPhase.feedback);
    expect(rig.speaking.active.value, isFalse);
    expect(rig.speaking.suspended.length, 1);
    final replay = rig.player.plays.single;
    expect(replay.id, 'replay-pen');
    expect(replay.step['audio'], rig.player.cached.single['audio']);
    expect(replay.step['board'], board);
    expect(rig.speaking.began.length, begins);
    expect(rig.speaking.cancellations, cancellations);
    replay.finish();
    await _flush();
    expect(rig.session.stepIndex, 0);
    expect(rig.session.phase, LessonPhase.waiting);
    expect(rig.speaking.resumed, rig.speaking.suspended);
    expect(rig.speaking.active.value, isTrue);
    expect(rig.speaking.began.length, begins);
    expect(rig.session.passed, isEmpty);
    expect(rig.session.deferred, isEmpty);
    expect(rig.session.skipped, isEmpty);
    expect(rig.player.plays.length, 1);
  });

  test(
    'navigation during cached correction makes its late completion inert',
    () async {
      final turn = _practice('turn');
      turn['practice']['target'] = 'Pen.';
      final rig = _Rig([turn, _audio('next')]);
      addTearDown(rig.dispose);
      await rig.session.start();
      rig.speaking.answer(
        const SpeakingResult(
          passed: false,
          confirmed: true,
          words: [
            {'word': 'pen', 'status': 'wrong', 'position': 1},
          ],
        ),
      );
      await _flush();
      final replay = rig.player.plays.single;
      rig.session.navigateCourse(1);
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.session.phase, LessonPhase.playing);
      expect(rig.player.plays.last.id, 'next');
      replay.finish();
      await _flush();
      expect(rig.session.stepIndex, 1);
      expect(rig.session.phase, LessonPhase.playing);
      expect(rig.speaking.resumeAttempts, isEmpty);
      expect(rig.session.passed, isEmpty);
      expect(rig.session.deferred, isEmpty);
    },
  );

  test(
    'closing the lesson during cached correction cannot restore old capture',
    () async {
      final turn = _practice('turn');
      turn['practice']['target'] = 'Pen.';
      final rig = _Rig([turn]);
      addTearDown(rig.dispose);
      await rig.session.start();
      rig.speaking.answer(
        const SpeakingResult(
          passed: false,
          confirmed: true,
          words: [
            {'word': 'pen', 'status': 'wrong', 'position': 1},
          ],
        ),
      );
      await _flush();
      final replay = rig.player.plays.single;
      rig.closeSession();
      replay.finish();
      await _flush();
      expect(rig.speaking.disposed, isTrue);
      expect(rig.speaking.resumeAttempts, isEmpty);
      expect(rig.session.passed, isEmpty);
      expect(rig.session.deferred, isEmpty);
      expect(rig.session.skipped, isEmpty);
    },
  );

  for (final mode in ['repeat', 'open']) {
    test(
      'snow leaves the $mode step in place with no retry or review entry',
      () async {
        var activations = 0;
        final rig = _Rig([
          _practice('snow-turn', mode),
          _practice('next'),
        ], onSnowEasterEgg: () => activations++);
        addTearDown(rig.dispose);
        await rig.session.start();
        final originalWait = rig.speaking.began.length;
        for (final attempt in [
          'snow-1',
          'snow-2',
          'snow-2',
          'snow-3',
          'snow-4',
        ]) {
          rig.speaking.answer(
            SpeakingResult(
              passed: false,
              snowEasterEgg: true,
              stepId: 'snow-turn',
              attemptId: attempt,
            ),
          );
        }
        await _flush();
        expect(activations, 4);
        expect(rig.session.phase, LessonPhase.waiting);
        expect(rig.speaking.began.length, originalWait);
        expect(rig.speaking.began.last.step, 'snow-turn');
        expect(rig.speaking.modelAnswer.value, isEmpty);
        expect(rig.session.deferred, isEmpty);
        expect(rig.player.plays, isEmpty);
        rig.speaking.answer(
          const SpeakingResult(passed: true, confirmed: true),
        );
        await _flush();
        expect(rig.session.passed, {'snow-turn'});
        expect(rig.session.deferred, isEmpty);
      },
    );
  }

  test('ten snow replies shuffle without repetition and suspend capture until the same prompt resumes', () async {
    final bank = _testBank({
      'snowEasterEgg': [for (var i = 0; i < 10; i++) _audio('snow-reply-$i')],
    });
    addTearDown(bank.reader.dispose);
    addTearDown(bank.dispose);
    var activations = 0;
    final rig = _Rig(
      [_practice('turn', 'open'), _practice('next')],
      feedbackBank: bank,
      onSnowEasterEgg: () => activations++,
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    for (var i = 0; i < 11; i++) {
      rig.speaking.answer(
        SpeakingResult(
          passed: false,
          snowEasterEgg: true,
          stepId: 'turn',
          attemptId: 'egg-$i',
        ),
      );
      expect(activations, i + 1);
      expect(rig.session.phase, LessonPhase.feedback);
      expect(rig.speaking.active.value, isFalse);
      await _flush();
      final clip = rig.player.plays.last;
      expect(clip.id, startsWith('snow-reply-'));
      expect(clip.step['publicFeedback'], true);
      expect(rig.speaking.active.value, isFalse);
      clip.finish();
      await _flush();
      expect(rig.session.phase, LessonPhase.waiting);
      expect(rig.speaking.active.value, isTrue);
      expect(rig.speaking.began.last.step, 'turn');
      expect(rig.session.deferred, isEmpty);
      expect(rig.session.passed, isEmpty);
      expect(rig.speaking.modelAnswer.value, isEmpty);
    }
    expect(
      rig.player.plays.take(10).map((clip) => clip.id).toSet(),
      hasLength(10),
    );
    expect(rig.player.plays[9].id, isNot(rig.player.plays[10].id));
  });

  testWidgets(
    'zone gestures and haptics fire before audio starts and recover capture after the tail',
    (tester) async {
      final bank = _testBank({
        'leoPoke': [for (var i = 0; i < 50; i++) _audio('poke-$i')],
      });
      final rig = _Rig([_practice('turn')], feedbackBank: bank);
      addTearDown(() {
        rig.dispose();
        bank.dispose();
        bank.reader.dispose();
      });
      final reactions = <TrialMotion>[];
      rig.avatar.ready = true;
      rig.avatar.attach((command) {
        if (command['type'] == 'trial-react' && command['kind'] == 'poke') {
          expect(rig.speaking.active.value, isFalse);
          reactions.add(command['motion'] as TrialMotion);
        }
      });
      try {
        await rig.session.start();
        rig.player.autoStart = false;
        rig.speaking.voiceDetected.value = true;
        rig.session.pokeLeo(LeoPokeZone.head);
        expect(reactions, isEmpty);
        rig.speaking.voiceDetected.value = false;
        for (var i = 0; i < 51; i++) {
          final zone = LeoPokeZone.values[i % 2];
          final enabled = i < 50;
          rig.session.setFeedbackPreferences(
            soundEffects: true,
            haptics: enabled,
          );
          final effects = rig.haptics.effects.length;
          rig.session.pokeLeo(zone);
          // Check before even yielding to a microtask or starting the clip.
          expect(reactions, hasLength(i + 1));
          expect(
            reactions.last,
            isIn(
              zone == LeoPokeZone.head
                  ? TrialMotion.headPokeReactions
                  : TrialMotion.bodyPokeReactions,
            ),
          );
          expect(
            rig.haptics.effects.skip(effects),
            enabled ? [StepEffect.pass] : isEmpty,
          );
          expect(rig.speaking.active.value, isFalse);
          expect(rig.session.phase, LessonPhase.feedback);
          rig.session.pokeLeo(zone);
          await tester.pump();
          expect(rig.player.plays, hasLength(i + 1));
          expect(
            rig.player.events,
            isNot(contains('effect:pass:play-and-record')),
          );
          final play = rig.player.plays.last;
          rig.player.onClipStarted?.call(play.step);
          expect(reactions, hasLength(i + 1));
          final drain = rig.player.drainBarrier = Completer<void>();
          play.finish();
          await tester.pump();
          expect(rig.speaking.active.value, isFalse);
          drain.complete();
          await tester.pump();
          expect(rig.speaking.active.value, isTrue);
          expect(rig.session.phase, LessonPhase.waiting);
          expect(rig.speaking.began.last.step, 'turn');
          rig.session.pokeLeo(zone);
          expect(reactions, hasLength(i + 1));
          await tester.pump(const Duration(milliseconds: 1500));
        }
        expect(
          rig.player.plays.take(50).map((clip) => clip.id).toSet(),
          hasLength(50),
        );
        expect(rig.player.plays[49].id, isNot(rig.player.plays[50].id));
        expect(rig.session.deferred, isEmpty);
        expect(rig.session.passed, isEmpty);
      } finally {
        rig.closeSession();
      }
    },
  );

  testWidgets(
    'idle after two finished nudges repeats silently and stops as soon as the mic rises',
    (tester) async {
      final bank = _testBank({
        'idleNudge': [_audio('nudge1'), _audio('nudge2')],
      });
      final effects = TrialClassroomEffects();
      final rig = _Rig(
        [_practice('turn')],
        feedbackBank: bank,
        classroomEffects: effects,
      );
      addTearDown(bank.reader.dispose);
      addTearDown(bank.dispose);
      addTearDown(effects.dispose);
      addTearDown(rig.dispose);
      final commands = <Map<String, Object?>>[];
      rig.avatar.ready = true;
      rig.avatar.attach(commands.add);
      Iterable<Map<String, Object?>> idle() =>
          commands.where((c) => c['kind'] == 'idle-alive');
      try {
        await rig.session.start();
        for (var i = 0; i < 2; i++) {
          await tester.pump(const Duration(milliseconds: 7500));
          expect(rig.player.plays, hasLength(i + 1));
          expect(rig.speaking.active.value, isFalse);
          expect(idle(), isEmpty);
          rig.player.plays.last.finish();
          await tester.pump();
          expect(rig.speaking.active.value, isTrue);
        }
        await tester.pump(const Duration(milliseconds: 11999));
        expect(idle(), isEmpty);
        await tester.pump(const Duration(milliseconds: 1));
        expect(idle(), hasLength(1));
        await tester.pump(const Duration(seconds: 14));
        expect(idle(), hasLength(2));
        expect(idle().last['motion'], isNot(idle().first['motion']));
        expect(rig.player.plays, hasLength(2));
        expect(rig.speaking.active.value, isTrue);
        rig.speaking.micLevel.value = .23;
        expect(commands.last['type'], 'trial-idle-stop');
        expect(rig.speaking.active.value, isTrue);
        rig.speaking.voiceDetected.value = true;
        await tester.pump(const Duration(seconds: 15));
        expect(idle(), hasLength(2));
        expect(rig.session.passed, isEmpty);
      } finally {
        rig.closeSession();
      }
    },
  );

  test('pinch progress is bounded and a release snaps at 35 percent', () async {
    final rig = _Rig([_practice('turn')]);
    addTearDown(rig.dispose);
    final scrubs = <double>[], snaps = <bool>[], reactions = <Object?>[];
    double camera = 0;
    rig.avatar.ready = true;
    rig.avatar.attach((command) {
      switch (command['type']) {
        case 'trial-focus-read':
          (command['read'] as void Function(double))(camera);
        case 'trial-focus-scrub':
          camera = command['progress'] as double;
          scrubs.add(camera);
        case 'trial-focus':
          snaps.add(command['closeUp'] as bool);
        case 'trial-react':
          if (command['kind'] == 'close-up-shy')
            reactions.add(command['motion']);
      }
    });
    await rig.session.start();
    final first = rig.session.beginLeoPinch()!;
    expect(first, 0);
    rig.session.scrubLeoPinch(first, 1.10);
    expect(scrubs.last, closeTo(.10 / .45, 1e-8));
    rig.session.endLeoPinch();
    expect(snaps, [false]);
    // Re-grabbing during the snap must start at the rendered distance.
    camera = .22;
    final second = rig.session.beginLeoPinch()!;
    expect(second, .22);
    rig.session.scrubLeoPinch(second, 1.25);
    expect(scrubs.last, closeTo(.22 + (.25 / .45) * .78, 1e-8));
    rig.session.endLeoPinch();
    expect(snaps, [false, true]);
    expect(reactions, [TrialMotion.closeUpShy]);
    camera = 1;
    final third = rig.session.beginLeoPinch()!;
    rig.session.scrubLeoPinch(third, .82);
    expect(scrubs.last, closeTo(1 - .18 / .35, 1e-8));
    rig.session.scrubLeoPinch(third, .65);
    expect(scrubs.last, closeTo(0, 1e-8));
    rig.session.endLeoPinch();
    expect(snaps.last, isFalse);
  });

  testWidgets(
    'two-finger continuous zoom reaches the wider lane, leaves taps and resets on speech',
    (tester) async {
      final rig = _Rig(
        [_practice('turn')],
        extraReplays: {'A pen, please.': _audio('slow-pen')},
      );
      addTearDown(rig.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 310);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final layout = LessonLayout(const Size(844, 310));
      final canvas = layout.avatarViewport;
      final motions = <TrialMotion>[], scrubs = <double>[], snaps = <bool>[];
      rig.avatar.ready = true;
      rig.avatar.attach((command) {
        if (command['kind'] == 'poke')
          motions.add(command['motion'] as TrialMotion);
        if (command['type'] == 'trial-focus')
          snaps.add(command['closeUp'] as bool);
        if (command['type'] == 'trial-focus-scrub')
          scrubs.add(command['progress'] as double);
      });
      try {
        await rig.session.start();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StepTrialPanel(session: rig.session, layout: layout),
            ),
          ),
        );
        final held = await tester.startGesture(canvas.center);
        await tester.pump(const Duration(milliseconds: 799));
        expect(rig.player.plays, isEmpty);
        await tester.pump(const Duration(milliseconds: 1));
        expect(rig.player.plays.single.id, 'slow-pen');
        expect(rig.player.plays.single.step['slowReplay'], true);
        expect(rig.speaking.active.value, false);
        expect(snaps, [true]);
        await held.up();
        expect(motions, isEmpty);
        rig.player.plays.single.finish();
        await tester.pump();
        expect(rig.speaking.active.value, true);
        expect(rig.session.passed, isEmpty);
        expect(snaps, [true, false]);
        snaps.clear();
        final x = 844 * .53;
        expect(x, greaterThan(canvas.right));
        await tester.tapAt(Offset(x, 40));
        expect(motions, isEmpty);
        final upper = await tester.startGesture(Offset(x, 68), pointer: 40);
        final lower = await tester.startGesture(Offset(x, 168), pointer: 41);
        for (var i = 0; i < 4; i++) {
          await upper.moveBy(const Offset(0, -7));
          await lower.moveBy(const Offset(0, 7));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 800));
        expect(rig.player.plays, hasLength(1));
        expect(snaps, isEmpty);
        expect(
          scrubs.where((x) => x > 0 && x < 1).toSet(),
          hasLength(greaterThan(1)),
        );
        expect(scrubs.last, closeTo(1, 1e-6));
        await upper.up();
        await lower.up();
        await tester.pump();
        expect(snaps, [true]);
        expect(motions, isEmpty);
        rig.speaking.voiceDetected.value = true;
        expect(snaps, [true, false]);
        rig.speaking.voiceDetected.value = false;
        await tester.tapAt(layout.reading.center);
        expect(motions, isEmpty);
        final finger = await tester.startGesture(
          Offset(canvas.center.dx, canvas.top + canvas.height * .4),
        );
        expect(motions, isEmpty);
        await finger.up();
        expect(motions.single, isIn(TrialMotion.headPokeReactions));
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pump();
        await tester.tapAt(
          Offset(canvas.center.dx, canvas.top + canvas.height * .66),
        );
        expect(motions.last, isIn(TrialMotion.bodyPokeReactions));
        expect(motions, hasLength(2));
      } finally {
        await tester.pumpWidget(const SizedBox());
        rig.closeSession();
      }
    },
  );

  test(
    'comfort plays support in place without recording a failed turn',
    () async {
      final bank = _testBank({
        'comfortEasterEgg': [for (var i = 0; i < 50; i++) _audio('comfort-$i')],
      });
      addTearDown(bank.reader.dispose);
      addTearDown(bank.dispose);
      final rig = _Rig(
        [_practice('turn', 'open'), _practice('next')],
        feedbackBank: bank,
        onSnowEasterEgg: () => fail('Comfort cannot start weather'),
      );
      addTearDown(rig.dispose);
      final motions = <TrialMotion>[];
      rig.avatar.ready = true;
      rig.avatar.attach((command) {
        if (command['motion'] case final TrialMotion motion)
          motions.add(motion);
      });
      await rig.session.start();
      for (var i = 0; i < 51; i++) {
        rig.speaking.answer(
          SpeakingResult(
            passed: false,
            comfortEasterEgg: true,
            stepId: 'turn',
            attemptId: 'comfort-$i',
          ),
        );
        await _flush();
        expect(rig.speaking.active.value, isFalse);
        expect(motions.last.moment, MotionMoment.support);
        rig.player.plays.last.finish();
        await _flush();
        expect(rig.speaking.active.value, isTrue);
        expect(rig.session.phase, LessonPhase.waiting);
        expect(rig.speaking.began.last.step, 'turn');
        expect(rig.session.deferred, isEmpty);
        expect(rig.session.passed, isEmpty);
        expect(rig.speaking.modelAnswer.value, isEmpty);
      }
      expect(
        rig.player.plays.take(50).map((clip) => clip.id).toSet(),
        hasLength(50),
      );
      expect(rig.player.plays[49].id, isNot(rig.player.plays[50].id));
    },
  );

  test(
    'wish and all romantic eggs activate weather and reply in place',
    () async {
      final activations = <WeatherAtmosphereMode>[];
      final effects = TrialClassroomEffects();
      final rig = _Rig(
        [_practice('turn')],
        classroomEffects: effects,
        onAtmosphereEasterEgg: activations.add,
        feedback: {
          'wishEasterEgg': [_audio('wish')],
          'cheersEasterEgg': [_audio('cheers')],
          'romanticAtmosphere': [_audio('romantic')],
        },
      );
      addTearDown(effects.dispose);
      addTearDown(rig.dispose);
      await rig.session.start();
      for (final (egg, mode, clip, kind) in [
        ('wish', WeatherAtmosphereMode.meteor, 'wish', TrialMagic.wish),
        ('rain', WeatherAtmosphereMode.rain, 'romantic', null),
        ('autumn', WeatherAtmosphereMode.autumn, 'romantic', null),
        ('lantern', WeatherAtmosphereMode.lantern, 'romantic', null),
        ('ocean', WeatherAtmosphereMode.ocean, 'romantic', null),
        ('bloom', WeatherAtmosphereMode.bloom, 'romantic', null),
        ('fish', WeatherAtmosphereMode.fish, 'romantic', null),
        ('puppy', WeatherAtmosphereMode.puppy, 'romantic', null),
        ('cheers', null, 'cheers', TrialMagic.cheers),
      ]) {
        final prior = activations.length;
        rig.speaking.answer(SpeakingResult(passed: false, magicEasterEgg: egg));
        expect(activations.length, prior + (mode == null ? 0 : 1));
        if (mode != null) expect(activations.last, mode);
        if (kind != null) expect(effects.magic.value?.kind, kind);
        expect(rig.speaking.active.value, false);
        await _flush();
        expect(rig.player.plays.last.id, clip);
        rig.player.plays.last.finish();
        await _flush();
        expect(rig.speaking.active.value, true);
        expect(rig.session.phase, LessonPhase.waiting);
        expect(rig.speaking.began.last.step, 'turn');
        expect(rig.session.passed, isEmpty);
        expect(rig.session.deferred, isEmpty);
      }
    },
  );

  test('only passes five and ten play the five-in-a-row clip', () async {
    final rig = _Rig(
      [for (var i = 1; i <= 10; i++) _practice('p$i')],
      feedback: {
        'correct': [_audio('nice')],
        'streakFivePraise': [_audio('five')],
        'closingPerfect': [_audio('perfect')],
      },
    );
    addTearDown(rig.dispose);
    await rig.session.start();
    for (var i = 1; i <= 10; i++) {
      rig.speaking.answer(SpeakingResult(passed: true, stepId: 'p$i'));
      await _flush();
      expect(rig.player.plays.last.id, i % 5 == 0 ? 'five' : 'nice');
      rig.player.plays.last.finish();
      await _flush();
    }
    await _flush();
    expect(rig.player.plays.last.id, 'perfect');
  });

  test(
    'closing rewards persistence before night, and night before ordinary',
    () async {
      for (final (attempts, hour, expected) in [
        (3, 23, 'persevere'),
        (1, 23, 'night'),
        (1, 14, 'ordinary'),
      ]) {
        final rig = _Rig(
          [_practice('turn')],
          localNow: () => DateTime(2026, 12, 5, hour),
          feedback: {
            'correct': [_audio('correct')],
            'unclear': [_audio('retry')],
            'closingPersevere': [_audio('persevere')],
            'closingWarmNight': [_audio('night')],
            'closing': [_audio('ordinary')],
          },
        );
        addTearDown(rig.dispose);
        await rig.session.start();
        for (var retry = 0; retry < attempts; retry++) {
          rig.speaking.answer(SpeakingResult(passed: false));
          await _flush();
          expect(rig.player.plays.last.id, 'retry');
          rig.player.plays.last.finish();
          await _flush();
        }
        rig.speaking.answer(SpeakingResult(passed: true));
        await _flush();
        expect(rig.player.plays.last.id, 'correct');
        rig.player.plays.last.finish();
        await _flush();
        expect(rig.player.plays.last.id, expected);
      }
    },
  );
}
