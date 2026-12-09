import 'dart:typed_data';

class StepAddressPrefix {
  const StepAddressPrefix(this.text, this.hash, this.bytes, this.visemes);
  final String text, hash;
  final Uint8List bytes;
  final List<dynamic> visemes;

  Map<String, dynamic> applyTo(
    Map<String, dynamic> body, {
    required double nameSeconds,
    required double bodyStart,
  }) {
    final spoken = body['speech'] as Map;
    final caption = '$text，${spoken['text']}';
    return {
      ...body,
      'speech': {...spoken, 'text': caption},
      'captionTimeline': [
        [0, caption],
      ],
      'visemes': [
        for (final cue in visemes.cast<Map>())
          if ((cue['time'] as num) < nameSeconds) cue,
        {'time': nameSeconds, 'id': 0},
        for (final cue in (body['visemes'] as List? ?? []).cast<Map>())
          {...cue, 'time': bodyStart + (cue['time'] as num)},
      ],
    };
  }
}
