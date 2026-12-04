import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/avatar/scene/render_budget.dart';

enum RenderPreset { high, medium, low }

class AppSettings extends ChangeNotifier {
  AppSettings({this.requestSpatialPermission});

  final Future<bool> Function()? requestSpatialPermission;
  bool spatialView = false;
  bool _requestingSpatial = false;
  String? spatialViewNotice;

  Future<void> setSpatialView(bool enabled) async {
    final request = requestSpatialPermission;
    if (request == null || _requestingSpatial || _disposed) return;
    if (!enabled) {
      await update(spatial: false);
      return;
    }
    _requestingSpatial = true;
    var allowed = false;
    try {
      // Called directly from the switch. Preserve Safari's user activation.
      allowed = await request();
    } catch (_) {
      // A denied or unavailable sensor leaves the 3D view centered.
    } finally {
      _requestingSpatial = false;
    }
    if (_disposed) return;
    if (allowed) {
      await update(spatial: true);
    } else {
      await disableUnavailableSpatialView();
    }
  }

  Future<void> disableUnavailableSpatialView() =>
      update(spatial: false, spatialNotice: '暂无法使用 3D 空间视角，请检查设备或权限。');
  RenderPreset preset = isMobileBrowser
      ? RenderPreset.medium
      : RenderPreset.high;
  bool adaptive = true;
  bool showCaptions = true;
  bool soundEffects = true;
  bool haptics = true;
  bool _disposed = false;
  int _revision = 0;
  Future<void> _saveQueue = Future.value();
  String? saveError;
  static const _channel = MethodChannel('glb/rendering');

  Map<String, Object?> get command => {
    'type': 'render-settings',
    'quality': preset.name,
    'adaptive': adaptive,
  };

  Future<void> load() async {
    final revision = _revision;
    try {
      final store = await SharedPreferences.getInstance();
      if (_disposed || revision != _revision) return;
      if (requestSpatialPermission != null) {
        spatialView = store.getBool('lesson.spatialView') ?? false;
      }
      final saved = store.getString('render.quality');
      preset =
          RenderPreset.values.where((p) => p.name == saved).firstOrNull ??
          (isMobileBrowser ? RenderPreset.medium : RenderPreset.high);
      adaptive = store.getBool('render.adaptive') ?? true;
      showCaptions = store.getBool('lesson.showCaptions') ?? true;
      soundEffects = store.getBool('lesson.soundEffects') ?? true;
      haptics = store.getBool('lesson.haptics') ?? true;
      notifyListeners();
      await _requestPlatformRate();
    } catch (_) {
      // A read failure leaves usable defaults, including in widget tests.
    }
  }

  Future<void> update({
    RenderPreset? quality,
    bool? automatic,
    bool? captions,
    bool? soundEffects,
    bool? haptics,
    bool? spatial,
    String? spatialNotice,
  }) async {
    preset = quality ?? preset;
    adaptive = automatic ?? adaptive;
    showCaptions = captions ?? showCaptions;
    this.soundEffects = soundEffects ?? this.soundEffects;
    this.haptics = haptics ?? this.haptics;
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
    final spatialEnabled = spatialView;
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
        final savedSpatial =
            requestSpatialPermission == null ||
            await store.setBool('lesson.spatialView', spatialEnabled);
        if (!saved ||
            !savedAuto ||
            !savedCaptions ||
            !savedSounds ||
            !savedHaptics ||
            !savedSpatial) {
          throw StateError('save failed');
        }
      } catch (_) {
        if (!_disposed) {
          saveError = '本次设置已生效，但未能保存到设备。';
          notifyListeners();
        }
      }
    });
    await _requestPlatformRate();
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
