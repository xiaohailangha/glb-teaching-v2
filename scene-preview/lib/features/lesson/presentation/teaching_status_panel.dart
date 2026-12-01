import 'package:flutter/material.dart';

import '../application/lesson_controller.dart';
import 'live_speech_caption.dart';

/// A reserved classroom lane: changing feedback never adds height to the board.
class TeachingStatusPanel extends StatelessWidget {
  const TeachingStatusPanel({super.key, required this.controller});

  final LessonController controller;

  static String feedbackFor(LessonController c, Map card) {
    final message = c.automaticFeedback;
    if (message.contains('进度暂未保存')) return '本次进度暂未保存。';
    if (message.contains('小结暂未同步')) return '本次小结暂未同步。';
    if (c.automaticState == 'error') {
      if (message.contains('麦克风')) return '麦克风尚未就绪。';
      if (message.contains('播放') || message.contains('声音')) return '声音暂未能播放。';
      return '本次语音请求未完成。';
    }
    if (card['answerLane'] == true && card['repair'] == null) {
      // An accepted choice already has a spoken reply and a visible outcome.
      // Keep the teacher's specific retry when the outcome is still unknown.
      return c.automaticState == 'waiting' ? message : '';
    }
    if (card['repair'] is Map) {
      switch (card['repair']['type']) {
        case 'meaning':
          return '这一处的意思需要调整。';
        case 'structure':
          return '这一处的接法需要调整。';
        case 'wording':
          return '这一处的用词需要调整。';
        case 'pronunciation':
          return '这一处的发音还不稳定。';
        default:
          return '这一处需要调整。';
      }
    }
    if (message.isEmpty) return '';
    if (card['guidedAddressee'] != null && c.automaticState == 'waiting') return message;
    if (c.automaticState == 'return') return '这一处已确认。';
    if (c.automaticState == 'assisted') return '这次表达使用了帮助。';
    if (c.automaticState == 'success') return '本次表达已确认。';
    if (message.contains('确认') ||
        message.contains('没听清') ||
        message.contains('未听清')) {
      return '这次表达尚未确认。';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final card = controller.teachingCard;
    if (card == null) return const SizedBox.shrink();
    final c = controller;
    final showTranscript = c.liveTranscript.isNotEmpty;
    final answerLane = card['answerLane'] == true;
    final capturing = answerLane && card['capturingSpeech'] == true;
    final processing =
        answerLane && c.automaticState == 'processing' && !c.coursePaused;
    final micError = answerLane && card['speechInputUnavailable'] == true;
    if (micError) {
      return Align(
        key: const ValueKey('teaching-status-lane'),
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('retry-speech-input'),
          onPressed: c.automaticStarting ? null : c.retrySpeechInput,
          icon: const Icon(Icons.mic_off_outlined, size: 18),
          label: const Text('重新开启麦克风'),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFFFD4A3),
            textStyle: const TextStyle(fontFamily: 'NotoSansSC', fontSize: 14),
          ),
        ),
      );
    }
    final feedback = feedbackFor(c, card);
    if (!showTranscript && feedback.isEmpty && !capturing && !processing) {
      return const SizedBox.expand(key: ValueKey('teaching-status-lane'));
    }
    final alert =
        card['repair'] != null ||
        c.automaticState == 'error' ||
        (!c.playing &&
            c.automaticState == 'waiting' &&
            (c.automaticFeedback.contains('确认') ||
                c.automaticFeedback.contains('没听清')));
    return Semantics(
      container: true,
      child: Column(
        key: const ValueKey('teaching-status-lane'),
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (feedback.isNotEmpty)
            Text(
              feedback,
              key: const ValueKey('teaching-evaluation-feedback'),
              maxLines: showTranscript ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 14,
                height: 1.3,
                color: alert
                    ? const Color(0xFFFFD4A3)
                    : const Color(0xFFBDE5DD),
              ),
            ),
          if (showTranscript || capturing || processing) ...[
            if (feedback.isNotEmpty) const SizedBox(height: 3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (answerLane) ...[
                  SizedBox(
                    width: 18,
                    height: 20,
                    child: capturing
                        ? const Icon(
                            Icons.mic_rounded,
                            size: 18,
                            color: Color(0xFFBDE5DD),
                            semanticLabel: '正在收音',
                            key: ValueKey('answer-microphone'),
                          )
                        : processing
                        ? const Center(
                            child: SizedBox.square(
                              dimension: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                color: Color(0xFFBDE5DD),
                                semanticsLabel: '正在确认',
                              ),
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 6),
                ],
                if (showTranscript)
                  Expanded(
                    child: LiveSpeechCaption(
                      key: const ValueKey('trial-live-caption'),
                      text: c.liveTranscript,
                      active: answerLane
                          ? capturing
                          : !c.coursePaused &&
                                !c.playing &&
                                c.automaticReading &&
                                c.automaticState != 'processing' &&
                                c.automaticState != 'success',
                      fontSize: 14,
                      maxLines: 2,
                    ),
                  )
                else if (capturing)
                  ExcludeSemantics(child: _VoiceLevel(c.micLevel)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _VoiceLevel extends StatelessWidget {
  const _VoiceLevel(this.level);
  final double level;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 20,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final weight in const [3.0, 7.0, 11.0, 7.0, 3.0])
          Container(
            width: 3,
            height: 3 + weight * level.clamp(0, 1),
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFBDE5DD),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    ),
  );
}
