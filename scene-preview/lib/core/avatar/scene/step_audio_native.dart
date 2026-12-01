import 'dart:typed_data';

import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'speech_player_native.dart';

class StepAudioPlayer {
  final _player = SpeechPlayer();
  Future<void> prepareMedia(Uint8List bytes, String hash) async {
    // The native player retains verified files. Web uses decoded AudioBuffers.
  }
  Stream<ProcessingState> get processingStateStream => _player.processingStateStream;
  Duration get position => _player.position;
  Future<void> unlockFromGesture() => _player.unlockFromGesture();
  Future<void> setVerifiedMedia(Uint8List bytes, String hash) => _player.setVerifiedMedia(bytes, hash);
  Future<void> seek(Duration position) => _player.seek(position);
  Future<void> play() => _player.play();
  Future<void> pause() => _player.pause();
  void useDuplexSession() => _player.useDuplexSession();
  void restoreAudioSession() => _player.restoreAudioSession();
  Future<void> dispose() => _player.dispose();
}
