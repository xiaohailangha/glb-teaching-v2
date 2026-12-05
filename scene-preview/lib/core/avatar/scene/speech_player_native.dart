import 'dart:io';
import 'dart:typed_data';

import 'course_resources.dart';

import 'package:just_audio/just_audio.dart';

class SpeechPlayer extends AudioPlayer {
  Future<void> setVerifiedMedia(Uint8List bytes, String hash) async {
    final generation = ++_sourceGeneration;
    final file = File(
      '${Directory.systemTemp.path}/snow-speaks-audio/$hash.mp3',
    );
    await file.parent.create(recursive: true);
    if (!await file.exists()) await file.writeAsBytes(bytes, flush: true);
    if (generation == _sourceGeneration) await setFilePath(file.path);
  }

  Future<void> setInMemoryWav(Uint8List wav) async {
    ++_sourceGeneration;
    await setAudioSource(_MemoryWavSource(wav));
  }

  int _sourceGeneration = 0;
  Future<void> setVerifiedBytes(Uint8List bytes, String hash) async {
    final generation = ++_sourceGeneration;
    final file = File(
      '${Directory.systemTemp.path}/snow-speaks-audio/$hash.wav',
    );
    await file.parent.create(recursive: true);
    if (!await file.exists()) await file.writeAsBytes(bytes, flush: true);
    if (generation != _sourceGeneration) return;
    await setFilePath(file.path);
  }

  @override
  Future<void> stop() {
    ++_sourceGeneration;
    return super.stop();
  }

  @override
  Future<void> dispose() {
    ++_sourceGeneration;
    return super.dispose();
  }

  Future<void> setCourseAsset(String path) async {
    final generation = ++_sourceGeneration;
    final data = await CourseResources.instance.load(path);
    final hash = CourseResources.instance.assets[path]!['sha256'];
    final file = File(
      '${Directory.systemTemp.path}/snow-speaks-audio/$hash.wav',
    );
    await file.parent.create(recursive: true);
    if (!await file.exists()) {
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
    }
    if (generation != _sourceGeneration) return;
    await setFilePath(file.path);
  }

  Future<void> unlockFromGesture() async {}
  void useDuplexSession() {}
  void restoreAudioSession() {}
  void cancelPendingSeek() {}
  Future<void> preloadAssets(
    List<String> paths, {
    bool strict = false,
    void Function(int, int)? onProgress,
  }) async {
    onProgress?.call(paths.length, paths.length);
  }
}

// just_audio uses this stream to play the learner WAV directly from memory.
// ignore: experimental_member_use
class _MemoryWavSource extends StreamAudioSource {
  _MemoryWavSource(this.bytes);
  final Uint8List bytes;

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final from = start ?? 0;
    final to = end ?? bytes.length;
    // ignore: experimental_member_use
    return StreamAudioResponse(
      sourceLength: bytes.length,
      contentLength: to - from,
      offset: from,
      stream: Stream.value(Uint8List.sublistView(bytes, from, to)),
      contentType: 'audio/wav',
    );
  }
}
