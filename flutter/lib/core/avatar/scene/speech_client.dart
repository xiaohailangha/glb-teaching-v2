import 'course_resources.dart';
import '../../app_origin.dart';
import '../../classroom_perf.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'asset_digest.dart';

import 'teaching_math.dart';
import 'speech_player.dart';
import 'phonetic_references.dart';
import '../../../features/lesson/domain/ipa_sounds.dart';

class SpeechClip {
  SpeechClip(this.path, this.cues, {this.remote = false, this.bytes});
  final Uint8List? bytes;
  final String path;
  final List<MouthCue> cues;
  final bool remote;
}

class SpeechClient {
  bool _disposed = false;
  void _checkCache() {
    if (_disposed) throw StateError('声音播放器已关闭');
    while (cache.length > 64) {
      final key = cache.keys.first;
      cache.remove(key);
      _verifiedInputs.remove(key);
    }
  }
  final _verifiedInputs = <String, ({String encoded, Object? cues, int size})>{};
  static final _guidedClips = <String, Future<Map<String, dynamic>>>{};
  static Future<Map<String, dynamic>> _guidedCatalog(String file) {
    if (!RegExp(r'^[a-z][a-z0-9_-]*$').hasMatch(file)) {
      return Future.error(const FormatException('无效的课堂音频目录'));
    }
    return _guidedClips.putIfAbsent(file, () async {
        try {
          final source = await rootBundle.loadString('assets/guided/$file.json');
          return jsonDecode(source) as Map<String, dynamic>;
        } catch (_) {
          _guidedClips.remove(file);
          rethrow;
        }
      });
  }

  static Future<void> preloadGuidedCatalog(String catalog) async {
    try {
      await _guidedCatalog(catalog);
    } catch (_) {
      // The next tap retries a failed background load.
    }
  }
  Future<SpeechClip> _verifiedInline(Map<String, dynamic> item, String error) async {
    final encoded = item['inlineAudio'] as String;
    final hash = item['sha256'] as String;
    final previous = _verifiedInputs[hash];
    // Only the exact already-verified immutable payload can use this fast path.
    // New bytes, size or timing metadata must still pass full validation.
    if (previous != null && identical(previous.encoded, encoded) &&
        identical(previous.cues, item['cues']) && previous.size == item['size'] &&
        cache.containsKey(hash)) {
      return cache[hash]!;
    }
    final bytes = classroomMeasure('audio-base64', () => base64Decode(encoded));
    if (bytes.length != item['size'] || await assetDigest(bytes) != hash) {
      throw StateError(error);
    }
    _checkCache();
    final clip = SpeechClip(hash, MouthCue.fromJson(item['cues']), bytes: bytes);
    _verifiedInputs[hash] = (encoded: encoded, cues: item['cues'], size: bytes.length);
    return cache[hash] = clip;
  }

  Future<SpeechClip> prepareVerified(Map<String, dynamic> item) async {
    _checkCache();
    if (item['kind'] == 'local-phonetic-reference') {
      return prepareVerified(
        await LocalPhoneticReferences.instance.asset(item['symbol'] as String),
      );
    }
    if (item['kind'] == 'local-guided-review') {
      final sentence = item['sentence'];
      final clips = await _guidedCatalog(
        item['catalog'] as String? ??
            (sentence == null ? 'review-words' : 'review-sentences'),
      );
      final clip = clips[sentence ?? item['word']];
      if (clip is! Map<String, dynamic>) {
        throw StateError('没有找到本课的示范音频');
      }
      return _verifiedInline(clip, '本课示范音频校验失败');
    }
    if (item['kind'] == 'guided-greeting') {
      if (item['voice'] != 403008 || item['inlineAudio'] is! String ||
          (item['inlineAudio'] as String).length > 400000 ||
          item['size'] is! int || (item['size'] as int) > 300000) {
        throw StateError('课堂称呼音频无效');
      }
      return _verifiedInline(item, '课堂称呼音频校验失败');
    }
    if (item['kind'] == 'teaching-pilot') {
      if (item['voice'] != 403008 ||
          item['expectedRevision'] is! String ||
          (item['expectedRevision'] as String).isEmpty ||
          item['revision'] != item['expectedRevision'] ||
          item['inlineAudio'] is! String ||
          (item['inlineAudio'] as String).length > 2000000 ||
          item['size'] is! int ||
          item['size'] <= 0 ||
          item['size'] > 1500000) {
        throw StateError('试用声音资料无效');
      }
      return _verifiedInline(item, '试用声音校验失败');
    }
    if (item['kind'] == 'phonetic-reference') {
      if (item['voice'] != 'phonetic-reference' ||
          item['inlineAudio'] is! String ||
          (item['inlineAudio'] as String).length > 270000 ||
          item['size'] is! int ||
          item['size'] <= 0 ||
          item['size'] > 200000)
        throw StateError('音标声音资料无效');
      return _verifiedInline(item, '音标声音校验失败');
    }
    if (item['voice'] != 403008) {
      throw StateError('当前声音与课程声线不一致，已停止播放');
    }
    final hash = item['sha256'] as String;
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) throw StateError('声音校验信息无效');
    final uri = Uri.parse(item['url'] as String);
    if (uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.host !=
            'glb-teaching-assets-1252505198.cos.ap-beijing.myqcloud.com' ||
        !uri.path.startsWith(
          '/courses/releases/${item['release']}/runtime/audio/',
        )) {
      throw StateError('正式声音地址无效');
    }
    if (cache.containsKey(hash)) return cache[hash]!;
    final response = await client
        .get(Uri.parse(item['url'] as String))
        .timeout(const Duration(seconds: 25));
    final bytes = response.bodyBytes;
    if (response.statusCode != 200 ||
        bytes.length != item['size'] ||
        await assetDigest(bytes) != hash) {
      throw StateError('声音文件校验未通过，请刷新后重试');
    }
    final cues = MouthCue.fromJson(item['cues']);
    _checkCache();
    return cache[hash] = SpeechClip(hash, cues, bytes: bytes);
  }

  final SpeechPlayer player = SpeechPlayer();
  void Function(Object error)? onPlaybackError;
  final http.Client client = http.Client();
  AudioRecorder? _recorder;
  final cache = <String, SpeechClip>{};
  final Uri origin = applicationOrigin;
  bool configured = false;
  int generation = 0;
  Timer? _limit;
  StreamSubscription<Uint8List>? _capture;
  BytesBuilder? _pcm;
  Completer<void>? _captureDone;
  int? recordingSession;
  bool finishing = false;
  Uri endpoint(String path) => origin.resolve(path);
  Future<void> init() async {
    try {
      final r = await client
          .get(endpoint('/api/speech/status'))
          .timeout(const Duration(seconds: 15));
      configured =
          r.statusCode == 200 && jsonDecode(r.body)['configured'] == true;
    } catch (_) {
      configured = false;
    }
  }

  Future<SpeechClip> prepare(
    String key,
    Map<String, dynamic> item, {
    bool curated = false,
  }) async {
    _checkCache();
    // Legacy authored lessons resolve their stable phoneme IDs to the same
    // packaged Cambridge sounds; bundled older recordings cannot take over.
    if (key.startsWith('phoneme_') || item['kind'] == 'phoneme') {
      final symbol = ipaSounds.entries
          .where((entry) => 'phoneme_${entry.value}' == key)
          .firstOrNull
          ?.key;
      if (symbol == null) throw StateError('当前音标暂无独立录音');
      return prepareVerified(
        await LocalPhoneticReferences.instance.asset(symbol),
      );
    }
    if (item['bundled'] == true &&
        (item['voice'] == 403008 || item['reference'] == true)) {
      return SpeechClip(key, MouthCue.fromJson(item['cues'], word: key));
    }
    if (curated || !configured || item['text'] == null) {
      throw StateError('同声线示范音频尚未准备好');
    }
    final text = item['text'].toString(),
        language = RegExp(r'[\u3400-\u9fff]').hasMatch(text) ? 'zh' : 'en';
    final cacheKey = '403008:$language:$text';
    if (cache.containsKey(cacheKey)) return cache[cacheKey]!;
    final response = await client
        .post(
          endpoint('/api/speech/tts'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'text': text,
            'language': language,
            'voice': 403008,
            'speed': 0,
          }),
        )
        .timeout(const Duration(seconds: 100));
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200 || data['usable'] != true) {
      throw StateError(data['error']?.toString() ?? '语音或口型时间数据不可用');
    }
    final path = data['audioUrl']?.toString() ?? '';
    if (!RegExp(r'^/api/speech/audio/[a-f0-9]{64}\.wav$').hasMatch(path)) {
      throw StateError('无效的语音地址');
    }
    _checkCache();
    return cache[cacheKey] = SpeechClip(
      endpoint(path).toString(),
      MouthCue.fromJson(data['cues']),
      remote: true,
    );
  }

  Future<void> play(
    SpeechClip clip,
    double rate,
    int token, {
    double startSeconds = 0,
  }) async {
    if (token != generation) return;
    if (clip.bytes != null) {
      await player.setVerifiedBytes(clip.bytes!, clip.path);
    } else if (clip.remote) {
      await player.setUrl(clip.path);
    } else {
      final path = 'assets/avatar/audio/${clip.path}.wav';
      if (CourseResources.instance.release != null) {
        await player.setCourseAsset(path);
      } else {
        await player.setAsset(path);
      }
    }
    if (token != generation) return;
    await player.setSpeed(rate);
    if (token != generation) return;
    if (startSeconds > 0) {
      await player.seek(
        Duration(microseconds: (startSeconds * 1000000).round()),
      );
      if (token != generation) return;
    }
    final playback = player.play();
    if (kIsWeb) {
      // The browser promise resolves when sound starts, so mouth motion must
      // wait for it instead of animating while a new clip is buffering.
      await playback;
    } else {
      // just_audio's native Future completes when playback ends or pauses.
      unawaited(
        playback.catchError((Object error) {
          if (token == generation) onPlaybackError?.call(error);
        }),
      );
    }
  }

  Future<void> stop() async {
    generation++;
    await Future.wait([player.stop(), cancelCapture()]);
  }

  double get seconds => player.position.inMicroseconds / 1e6;
  double get duration => (player.duration?.inMicroseconds ?? 0) / 1e6;
  Future<void> startCapture({
    required int session,
    required void Function(String, Map<String, dynamic>) emit,
    required String text,
    required String mode,
  }) async {
    await cancelCapture();
    final token = generation;
    recordingSession = session;
    finishing = false;
    final recorder = _recorder ??= AudioRecorder();
    try {
      if (!await recorder.hasPermission()) throw StateError('请允许使用麦克风后再试');
      if (recordingSession != session || token != generation) return;
      _pcm = BytesBuilder(copy: false);
      _captureDone = Completer<void>();
      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      if (recordingSession != session || token != generation) {
        await recorder.cancel();
        return;
      }
      _capture = stream.listen(
        (bytes) {
          if (recordingSession == session) _pcm?.add(bytes);
        },
        onDone: () {
          if (!(_captureDone?.isCompleted ?? true)) _captureDone!.complete();
        },
      );
      emit('capture', {'session': session, 'state': 'recording', 'mode': mode});
      _limit = Timer(
        const Duration(seconds: 15),
        () =>
            finishCapture(session: session, emit: emit, text: text, mode: mode),
      );
    } catch (e) {
      if (recordingSession == session) {
        await cancelCapture();
        emit('capture', {
          'session': session,
          'state': 'error',
          'message': e.toString(),
        });
      }
    }
  }

  Future<void> finishCapture({
    required int session,
    required void Function(String, Map<String, dynamic>) emit,
    required String text,
    required String mode,
  }) async {
    if (recordingSession != session || finishing) return;
    finishing = true;
    _limit?.cancel();
    try {
      await _recorder?.stop();
      await _captureDone?.future.timeout(const Duration(seconds: 2));
      if (recordingSession != session) return;
      final pcm = _pcm?.takeBytes() ?? Uint8List(0);
      _pcm = null;
      if (pcm.length < 8000) throw StateError('录音太短，请再试一次');
      emit('capture', {
        'session': session,
        'state': 'processing',
        'mode': mode,
      });
      final path = mode == 'recognize'
          ? '/api/speech/recognize'
          : '/api/speech/assess?text=${Uri.encodeComponent(text)}';
      final response = await client
          .post(
            endpoint(path),
            headers: {'Content-Type': 'audio/wav'},
            body: pcmToWav(pcm),
          )
          .timeout(const Duration(seconds: 100));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (recordingSession != session) return;
      if (response.statusCode != 200) {
        throw StateError(data['error']?.toString() ?? '语音处理失败');
      }
      recordingSession = null;
      emit('capture', {
        'session': session,
        'state': 'done',
        'mode': mode,
        ...data,
      });
    } catch (e) {
      if (recordingSession == session) {
        recordingSession = null;
        emit('capture', {
          'session': session,
          'state': 'error',
          'message': e.toString(),
        });
      }
    }
  }

  Future<void>? _cancelingCapture;
  Future<void> cancelCapture() => _cancelingCapture ??= _cancelCapture()
      .whenComplete(() => _cancelingCapture = null);

  Future<void> _cancelCapture() async {
    final capture = _capture, done = _captureDone;
    _capture = null;
    _captureDone = null;
    recordingSession = null;
    _limit?.cancel();
    _pcm = null;
    finishing = false;
    await _recorder?.cancel();
    await capture?.cancel();
    if (done != null && !done.isCompleted) done.complete();
  }

  Future<void> dispose() async {
    _disposed = true;
    generation++;
    onPlaybackError = null;
    cache.clear();
    _verifiedInputs.clear();
    await cancelCapture();
    await _recorder?.dispose();
    await player.dispose();
    client.close();
  }
}

Uint8List pcmToWav(Uint8List pcm) {
  final out = Uint8List(44 + pcm.length), v = ByteData.sublistView(out);
  void text(int at, String s) {
    out.setAll(at, ascii.encode(s));
  }

  text(0, 'RIFF');
  v.setUint32(4, 36 + pcm.length, Endian.little);
  text(8, 'WAVEfmt ');
  v.setUint32(16, 16, Endian.little);
  v.setUint16(20, 1, Endian.little);
  v.setUint16(22, 1, Endian.little);
  v.setUint32(24, 16000, Endian.little);
  v.setUint32(28, 32000, Endian.little);
  v.setUint16(32, 2, Endian.little);
  v.setUint16(34, 16, Endian.little);
  text(36, 'data');
  v.setUint32(40, pcm.length, Endian.little);
  out.setAll(44, pcm);
  return out;
}
