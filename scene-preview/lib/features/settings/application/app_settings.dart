import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/avatar/scene/render_budget.dart';
import '../../../core/avatar/trial_studio_light.dart'
    show TrialStudioTimeMode, parseTrialStudioTimeMode;

enum RenderPreset { high, medium, low }

class AppSettings extends ChangeNotifier {
  AppSettings({
    this.requestSpatialPermission,
    this.requestInitialSpatialPermission,
  });

  static const studioTimeModeKey = 'trial.studioTimeMode';

  final Future<bool> Function()? requestSpatialPermission;
  final Future<bool> Function()? requestInitialSpatialPermission;
  bool spatialView = true;
  bool _spatialAllowed = false, _askedOnEntry = false;
  int _spatialEpoch = 0;
  bool _entryRequestPending = false;
  bool get spatialActive => spatialView && _spatialAllowed;
  String? spatialViewNotice;

  Future<void> requestSpatialOnEntry() async {
    final request = requestInitialSpatialPermission ?? requestSpatialPermission;
    if (!spatialView ||
        _askedOnEntry ||
        _entryRequestPending ||
        request == null ||
        _disposed)
      return;
    _entryRequestPending = true;
    final epoch = ++_spatialEpoch;
    final allowed = await _askSpatial(request);
    _entryRequestPending = false;
    if (_disposed || epoch != _spatialEpoch) return;
    _askedOnEntry = allowed;
    _spatialAllowed = allowed;
    if (allowed) notifyListeners();
  }

  Future<void> setSpatialView(bool enabled) async {
    final request = requestSpatialPermission;
    if (request == null || _disposed) return;
    final epoch = ++_spatialEpoch;
    if (!enabled) {
      // An explicit off switch invalidates any result still in flight.
      await update(spatial: false);
      return;
    }
    final allowed = await _askSpatial(request);
    if (_disposed || epoch != _spatialEpoch) return;
    _askedOnEntry = allowed;
    _spatialAllowed = allowed;
    await update(
      spatial: true,
      spatialNotice: allowed ? null : '暂无法使用 3D 空间视角，请检查设备或权限。',
    );
  }

  Future<bool> _askSpatial(Future<bool> Function() request) async {
    try {
      // The browser API runs on the original gesture stack.
      return await request();
    } catch (_) {
      return false;
    }
  }

  void spatialSensorUnavailable() {
    if (!_spatialAllowed || _disposed) return;
    _spatialAllowed = false;
    notifyListeners();
  }

  RenderPreset preset = isMobileBrowser
      ? RenderPreset.medium
      : RenderPreset.high;
  bool adaptive = true;
  TrialStudioTimeMode studioTimeMode = TrialStudioTimeMode.auto;
  bool showCaptions = true;
  bool soundEffects = true;
  bool haptics = true;
  bool wakeLeo = true;
  bool _disposed = false;
  int _revision = 0;
  Future<void> _saveQueue = Future.value();
  String? saveError;
  static const _channel = MethodChannel('glb/rendering');

  Map<String, Object?> get command => {
    'type': 'render-settings',
    'quality': preset.name,
    'adaptive': adaptive,
    'studioTimeMode': studioTimeMode.name,
  };

  Future<void> load() async {
    final revision = _revision;
    try {
      final store = await SharedPreferences.getInstance();
      if (_disposed || revision != _revision) return;
      if (requestSpatialPermission != null) {
        spatialView = store.getBool('lesson.spatialView') ?? true;
      }
      final saved = store.getString('render.quality');
      preset =
          RenderPreset.values.where((p) => p.name == saved).firstOrNull ??
          (isMobileBrowser ? RenderPreset.medium : RenderPreset.high);
      adaptive = store.getBool('render.adaptive') ?? true;
      studioTimeMode = parseTrialStudioTimeMode(
        store.getString(studioTimeModeKey),
      );
      showCaptions = store.getBool('lesson.showCaptions') ?? true;
      soundEffects = store.getBool('lesson.soundEffects') ?? true;
      haptics = store.getBool('lesson.haptics') ?? true;
      wakeLeo = store.getBool('lesson.wakeLeo') ?? true;
      notifyListeners();
      unawaited(_requestPlatformRate().catchError((Object _) {}));
    } catch (_) {
      // A read failure leaves usable defaults, including in widget tests.
    }
  }

  Future<void> update({
    RenderPreset? quality,
    bool? automatic,
    TrialStudioTimeMode? studioTimeMode,
    bool? captions,
    bool? soundEffects,
    bool? haptics,
    bool? wakeLeo,
    bool? spatial,
    String? spatialNotice,
  }) async {
    preset = quality ?? preset;
    adaptive = automatic ?? adaptive;
    this.studioTimeMode = studioTimeMode ?? this.studioTimeMode;
    showCaptions = captions ?? showCaptions;
    this.soundEffects = soundEffects ?? this.soundEffects;
    this.haptics = haptics ?? this.haptics;
    this.wakeLeo = wakeLeo ?? this.wakeLeo;
    if (spatial != null) {
      spatialView = spatial;
      spatialViewNotice = spatialNotice;
    }
    _revision++;
    saveError = null;
    notifyListeners();
    final qualityName = preset.name, auto = adaptive;
    final subtitles = showCaptions;
    final sounds = this.soundEffects, vibration = this.haptics;
    _saveQueue = _saveQueue.then((_) async {
      try {
        final store = await SharedPreferences.getInstance();
        final saved = await store.setString('render.quality', qualityName);
        final savedAuto = await store.setBool('render.adaptive', auto);
        final savedCaptions = await store.setBool(
          'lesson.showCaptions',
          subtitles,
        );
        final savedSounds = await store.setBool('lesson.soundEffects', sounds);
        final savedHaptics = await store.setBool('lesson.haptics', vibration);
        final savedWake =
            wakeLeo == null || await store.setBool('lesson.wakeLeo', wakeLeo);
        final savedSpatial =
            spatial == null ||
            requestSpatialPermission == null ||
            await store.setBool('lesson.spatialView', spatial);
        final savedStudioTime =
            studioTimeMode == null ||
            await store.setString(studioTimeModeKey, studioTimeMode.name);
        if (!saved ||
            !savedAuto ||
            !savedCaptions ||
            !savedSounds ||
            !savedHaptics ||
            !savedWake ||
            !savedSpatial ||
            !savedStudioTime) {
          throw StateError('save failed');
        }
      } catch (_) {
        if (!_disposed) {
          saveError = '本次设置已生效，但未能保存到设备。';
          notifyListeners();
        }
      }
    });
    if (studioTimeMode == null || quality != null) await _requestPlatformRate();
    await _saveQueue;
  }

  Future<void> _requestPlatformRate() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setProfile', {'quality': preset.name});
    } on MissingPluginException {
      /* Unsupported host: browser cadence still works. */
    } on PlatformException {
      /* System ultimately decides the supported mode. */
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
