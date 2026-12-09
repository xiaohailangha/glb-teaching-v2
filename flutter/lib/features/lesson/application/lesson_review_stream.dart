import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../auth/auth_api.dart';

/// The server sends provisional copy followed by a validated final review.
class LessonReviewStream extends ValueNotifier<String> {
  LessonReviewStream() : super('');

  static final _forbidden = RegExp(
    r'分数|得分|评分|音素|音标|语法|声学|置信|阈值|准确率|完成度|模型|'
    r'齿龈|爆破音|擦音|鼻音|音节|辅音|元音|浊音|时态|主语|谓语|主谓|宾语|介词|'
    r'对着镜子|心里(?:先)?过一遍|多听[、，, ]*多读|(?:留|给自己)[^。！？]{0,6}准备时间|慢慢来|'
    r'百分之|\d+(?:\.\d+)?\s*(?:分(?!钟)|%|％)|[零〇一二两三四五六七八九十百千万点]+分(?!钟)',
  );
  static const _maximumLength = 450;
  static final _whitespace = RegExp(r'\s+', unicode: true);
  static const _deadline = Duration(seconds: 12);
  Completer<void>? _abort;
  var _target = <int>[];
  int _shown = 0;
  Timer? _typeTimer;
  bool _disposed = false, _visible = false;
  bool _final = false;
  final linksReady = ValueNotifier<bool>(false);
  String _draft = '';

  int _length(String text) => text.replaceAll(_whitespace, '').runes.length;
  void showOffline(String text) => _showFinal(text);

  void _showFinal(String text) {
    _final = true;
    _reveal(text);
  }

  void show() {
    _visible = true;
    if (_draft.isNotEmpty) _reveal(_draft);
  }

  void reset() {
    final abort = _abort;
    _abort = null;
    if (abort != null && !abort.isCompleted) abort.complete();
    _typeTimer?.cancel();
    _typeTimer = null;
    _visible = false;
    _final = false;
    linksReady.value = false;
    _draft = '';
    _target = [];
    _shown = 0;
    value = '';
  }

  String? _accepted(Map payload) {
    final raw = payload['review'];
    if (raw is! String) return null;
    final review = raw.trim();
    final length = _length(review);
    return length > 0 &&
            length <= _maximumLength &&
            !_forbidden.hasMatch(review)
        ? review
        : null;
  }

  void _reveal(String text) {
    if (_disposed) return;
    _draft = text;
    if (!_visible) return;
    final next = text.runes.toList();
    var shared = 0;
    while (shared < next.length &&
        shared < _shown &&
        _target[shared] == next[shared]) {
      shared++;
    }
    _shown = shared;
    _target = next;
    if (_shown == 0 || _shown == next.length) _paint();
    if (_shown < next.length) {
      _typeTimer ??= Timer.periodic(
        const Duration(milliseconds: 28),
        (_) => _paint(),
      );
    }
  }

  void _paint() {
    final remaining = _target.length - _shown;
    _shown += math.min(
      remaining,
      remaining > 80
          ? 4
          : remaining > 30
          ? 2
          : 1,
    );
    value = String.fromCharCodes(_target.take(_shown));
    if (_shown == _target.length) {
      linksReady.value = _final && _shown > 0;
      _typeTimer?.cancel();
      _typeTimer = null;
    }
  }

  Future<void> load(
    AuthApi api,
    Map<String, Object> evidence, {
    required String Function() offlineReview,
  }) async {
    if (_disposed) return;
    final abort = _abort = Completer<void>();
    bool current() => !_disposed && identical(_abort, abort);
    final clock = Stopwatch()..start();
    final timeout = Timer(_deadline, () {
      if (!abort.isCompleted) abort.complete();
    });
    var streamExpected = true;
    try {
      final request =
          http.AbortableRequest(
              'POST',
              api.origin.resolve('/api/auth/guided/lesson-review'),
              abortTrigger: abort.future,
            )
            ..headers.addAll({
              'Content-Type': 'application/json',
              'Accept': 'text/event-stream',
            })
            ..body = jsonEncode(evidence);
      final response = await api.client.send(request).timeout(_deadline);
      if (!current()) return;
      if (response.statusCode != 200) {
        showOffline(offlineReview());
        return;
      }
      streamExpected =
          response.headers['content-type']?.startsWith('text/event-stream') ??
          false;
      if (!streamExpected) {
        // Compatibility with the previous trial server during a rollback.
        final body = await response.stream.bytesToString().timeout(
          _deadline - clock.elapsed,
        );
        final review = _accepted(jsonDecode(body) as Map);
        if (current()) {
          if (review == null) {
            showOffline(offlineReview());
          } else {
            _final = true;
            _draft = review;
            if (_visible) {
              value = review;
              linksReady.value = true;
            }
          }
        }
        return;
      }
      var size = 0;
      final lines = response.stream
          .map((chunk) {
            size += chunk.length;
            if (size > 16384) throw const FormatException('Review too large');
            return chunk;
          })
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(_deadline - clock.elapsed);
      final draft = StringBuffer();
      await for (final line in lines) {
        if (!current()) return;
        if (!line.startsWith('data:')) continue;
        final payload = jsonDecode(line.substring(5)) as Map;
        if (payload.containsKey('review')) {
          final review = _accepted(payload);
          if (review != null) {
            _showFinal(review);
            return;
          }
          break;
        }
        if (payload['delta'] case final String delta) {
          draft.write(delta);
          final text = draft.toString().trimLeft();
          if (_length(text) <= _maximumLength && !_forbidden.hasMatch(text)) {
            _reveal(text);
          }
        }
      }
      if (current()) showOffline(offlineReview());
    } catch (_) {
      // A broken stream can never leave half a review on the summary.
      if (current() && streamExpected) showOffline(offlineReview());
    } finally {
      timeout.cancel();
      if (!abort.isCompleted) abort.complete();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _typeTimer?.cancel();
    linksReady.dispose();
    super.dispose();
  }
}
