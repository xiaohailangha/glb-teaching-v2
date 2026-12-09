// Native Flutter Easter Egg Showcase & Inspection Hall ("彩蛋大审阅厅").
// Lets the user inspect all 11 native 60fps visual effects (8 romantic V42
// atmospheres + V29 snowdrifts + Kamuro fireworks + interactive Monument Valley
// Door with initialization letter-streaming & portal dive) across all 5 stage
// backdrops on iOS, Android, and Web.
import 'package:flutter/material.dart';

import 'door_stage.dart';
import 'snow_eggs.dart' show SnowEggsView;
import 'weather_atmosphere_stage.dart';

/// Exact `.stage.night` velvet midnight backdrop from `snow-speaks-easter-eggs-v42.html`.
const LinearGradient kSnowEggsNightGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: [0.0, 0.68, 1.0],
  colors: [Color(0xFF161926), Color(0xFF242636), Color(0xFF2E2C38)],
);

/// True when [mode] is one of the 8 romantic V42 easter egg atmospheres that
/// expects a deep midnight backdrop instead of bright daytime grey/white.
bool isRomanticEggAtmosphere(WeatherAtmosphereMode mode) =>
    mode != WeatherAtmosphereMode.none && mode != WeatherAtmosphereMode.snow;

enum SnowEggStageBackdrop {
  night('深夜静谧'),
  klein('克莱因蓝'),
  evening('暮色微醺'),
  day('日间画室'),
  gallery('纯白展厅');

  const SnowEggStageBackdrop(this.label);
  final String label;

  Gradient get gradient => switch (this) {
    SnowEggStageBackdrop.night => kSnowEggsNightGradient,
    SnowEggStageBackdrop.klein => const RadialGradient(
      center: Alignment(0.30, -0.28),
      radius: 1.05,
      stops: [0.0, 0.52, 1.0],
      colors: [Color(0xFF1F64F0), Color(0xFF1042C4), Color(0xFF072070)],
    ),
    SnowEggStageBackdrop.evening => const LinearGradient(
      begin: Alignment(-0.35, -1.0),
      end: Alignment(0.35, 1.0),
      stops: [0.0, 0.72, 1.0],
      colors: [Color(0xFF523E34), Color(0xFF7D675A), Color(0xFF73645D)],
    ),
    SnowEggStageBackdrop.day => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0.0, 0.72, 1.0],
      colors: [Color(0xFF444444), Color(0xFF747474), Color(0xFF767676)],
    ),
    SnowEggStageBackdrop.gallery => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0.0, 0.52, 1.0],
      colors: [Color(0xFFF3F5F9), Color(0xFFFFFFFF), Color(0xFFEDF1F7)],
    ),
  };
}

class _EggSpec {
  const _EggSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    this.atmosphere,
  });

  final String id;
  final String title;
  final String subtitle;
  final WeatherAtmosphereMode? atmosphere;
}

const List<_EggSpec> _kGallerySpecs = [
  _EggSpec(
    id: 'ocean',
    title: '深海荧光',
    subtitle: '荧光海浪、水母微光与折纸小船随倾角轻轻摇曳',
    atmosphere: WeatherAtmosphereMode.ocean,
  ),
  _EggSpec(
    id: 'rain',
    title: '春雨涟漪',
    subtitle: '细密雨丝随风倾斜，金色水面激起层层涟漪水花',
    atmosphere: WeatherAtmosphereMode.rain,
  ),
  _EggSpec(
    id: 'meteor',
    title: '流星许愿',
    subtitle: '银河星尘横跨夜空，暖金流星拖尾划过海面微光',
    atmosphere: WeatherAtmosphereMode.meteor,
  ),
  _EggSpec(
    id: 'firework',
    title: '漫天烟花',
    subtitle: '锦冠垂柳烟花升空绽放，二次闪烁金粉缓缓垂落',
  ),
  _EggSpec(
    id: 'blossom',
    title: '秋叶金风',
    subtitle: '弹性金枝随风弯垂，立体枫叶自然飘落旋转',
    atmosphere: WeatherAtmosphereMode.autumn,
  ),
  _EggSpec(
    id: 'lantern',
    title: '天灯祈愿',
    subtitle: '暖橘孔明灯携带摇曳烛火冉冉升入深邃夜空',
    atmosphere: WeatherAtmosphereMode.lantern,
  ),
  _EggSpec(
    id: 'bloom',
    title: '花海盛放',
    subtitle: '藤蔓自屏幕边缘有机生长，繁花次第绽放飘瓣',
    atmosphere: WeatherAtmosphereMode.bloom,
  ),
  _EggSpec(
    id: 'fish',
    title: '锦鲤戏水',
    subtitle: '灵动鱼群结队游弋转向，吐出晶莹上升气泡',
    atmosphere: WeatherAtmosphereMode.fish,
  ),
  _EggSpec(
    id: 'puppy',
    title: '萌犬撒欢',
    subtitle: '泰迪、可卡颇与哈士奇结伴小跑、留爪印、撒娇汪汪',
    atmosphere: WeatherAtmosphereMode.puppy,
  ),
  _EggSpec(
    id: 'snow',
    title: '冬夜瑞雪',
    subtitle: '立体双层雪坡堆积、雪花弹跳飞溅与轻风扬雪',
    atmosphere: WeatherAtmosphereMode.snow,
  ),
  _EggSpec(
    id: 'door',
    title: '推门迎新',
    subtitle: '未初始化好时字母持续从门内往外吹；初始化完成直接穿门开课',
  ),
];

class SnowEggsGalleryPage extends StatefulWidget {
  const SnowEggsGalleryPage({
    super.key,
    this.initialMode = 'ocean',
    this.activeClassroomMode,
    this.onApplyToClassroom,
    this.onClose,
  });

  final String initialMode;
  final WeatherAtmosphereMode? activeClassroomMode;
  final ValueChanged<WeatherAtmosphereMode>? onApplyToClassroom;
  final VoidCallback? onClose;

  @override
  State<SnowEggsGalleryPage> createState() => _SnowEggsGalleryPageState();
}

class _SnowEggsGalleryPageState extends State<SnowEggsGalleryPage> {
  static const Color _mint = Color(0xFFBDE5DD);

  late String _mode = _normalizeMode(widget.initialMode);
  SnowEggStageBackdrop _backdrop = SnowEggStageBackdrop.night;
  double _tiltX = 0.28;
  int _replayGeneration = 0;
  int _snowGustPulse = 0;
  bool _hudVisible = true;

  // Interactive Door preview state (supports both '初始化吹字母进度态' & '3步登录穿门态').
  DoorLoginStep _doorStep = DoorLoginStep.entering;
  bool _doorFastWelcome = true;
  bool _doorSceneReady = false;
  bool _doorArrived = false;
  final TextEditingController _phone = TextEditingController(text: '13800138000');
  final TextEditingController _code = TextEditingController(text: '629408');
  final TextEditingController _nick = TextEditingController(text: '小雪');
  final FocusNode _fPhone = FocusNode();
  final FocusNode _fCode = FocusNode();
  final FocusNode _fNick = FocusNode();

  static String _normalizeMode(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'autumn') return 'blossom';
    if (lower == 'wish') return 'meteor';
    for (final spec in _kGallerySpecs) {
      if (spec.id == lower) return spec.id;
    }
    return 'ocean';
  }

  _EggSpec get _currentSpec =>
      _kGallerySpecs.firstWhere((s) => s.id == _mode, orElse: () => _kGallerySpecs.first);

  @override
  void initState() {
    super.initState();
    if (_mode == 'door') {
      _backdrop = SnowEggStageBackdrop.gallery;
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _nick.dispose();
    _fPhone.dispose();
    _fCode.dispose();
    _fNick.dispose();
    super.dispose();
  }

  void _selectMode(String next) {
    setState(() {
      _mode = next;
      _replayGeneration++;
      if (next == 'door') {
        _backdrop = SnowEggStageBackdrop.gallery;
        _resetDoorInitDemo();
      } else if (_backdrop == SnowEggStageBackdrop.gallery) {
        _backdrop = SnowEggStageBackdrop.night;
      }
    });
  }

  void _resetDoorInitDemo() {
    _doorStep = DoorLoginStep.entering;
    _doorFastWelcome = true;
    _doorSceneReady = false;
    _doorArrived = false;
  }

  void _startDoorLoginFlowDemo() {
    setState(() {
      _replayGeneration++;
      _doorFastWelcome = false;
      _doorSceneReady = false;
      _doorArrived = false;
      _doorStep = DoorLoginStep.phone;
    });
  }

  void _replay() {
    setState(() {
      _replayGeneration++;
      if (_mode == 'snow') {
        _snowGustPulse++;
      } else if (_mode == 'door') {
        _resetDoorInitDemo();
      }
    });
  }

  Widget _buildActiveEffect() {
    final key = ValueKey('$_mode-$_replayGeneration');
    if (_mode == 'door') {
      return DoorLoginStage(
        key: key,
        step: _doorStep,
        fastWelcome: _doorFastWelcome,
        sceneReady: _doorSceneReady,
        returningNickname: _nick.text.trim().isEmpty ? '小雪' : _nick.text.trim(),
        phoneController: _phone,
        codeController: _code,
        nicknameController: _nick,
        phoneFocus: _fPhone,
        codeFocus: _fCode,
        nicknameFocus: _fNick,
        onSubmitPhone: () => setState(() => _doorStep = DoorLoginStep.code),
        onSubmitCode: () => setState(() => _doorStep = DoorLoginStep.nickname),
        onSubmitNickname: () => setState(() => _doorStep = DoorLoginStep.entering),
        onBackFromCode: () => setState(() => _doorStep = DoorLoginStep.phone),
        onBackFromNickname: () => setState(() => _doorStep = DoorLoginStep.code),
        onPortalArrived: () => setState(() => _doorArrived = true),
      );
    }
    if (_mode == 'snow') {
      return WeatherAtmosphere(
        key: key,
        mode: WeatherAtmosphereMode.snow,
        tiltX: _tiltX,
        gustPulse: _snowGustPulse,
      );
    }
    return SnowEggsView(
      key: key,
      mode: _mode,
      tiltX: _tiltX,
    );
  }

  Widget _pill({
    Key? key,
    required String label,
    required bool active,
    required VoidCallback onTap,
    bool accentAction = false,
  }) {
    final bg = active
        ? _mint
        : accentAction
        ? const Color(0x3376BAFF)
        : const Color(0xB8141A26);
    final fg = active ? const Color(0xFF101820) : const Color(0xFFEAF2F8);
    final border = active
        ? _mint
        : accentAction
        ? const Color(0x78A0D6FF)
        : const Color(0x2EFFFFFF);
    return Semantics(
      button: true,
      selected: active,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              height: 1.15,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = _currentSpec;
    final canApply =
        widget.onApplyToClassroom != null && spec.atmosphere != null;
    final isApplied =
        canApply && widget.activeClassroomMode == spec.atmosphere;

    return Scaffold(
      backgroundColor: const Color(0xFF161926),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Stage backdrop with smooth 550ms transition (matching v42.html `.stage`)
          if (_mode != 'door')
            AnimatedContainer(
              duration: const Duration(milliseconds: 550),
              curve: Curves.easeInOut,
              decoration: BoxDecoration(gradient: _backdrop.gradient),
            ),

          // 2. Tap blank area to toggle HUD for unobstructed full-screen viewing
          GestureDetector(
            key: const ValueKey('eggs-gallery-stage-tap'),
            behavior: HitTestBehavior.translucent,
            onTap: _mode == 'door' && !_doorFastWelcome
                ? null
                : () => setState(() => _hudVisible = !_hudVisible),
            child: _buildActiveEffect(),
          ),

          // 3. Door arrival toast inside gallery preview
          if (_mode == 'door' && _doorArrived)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xCC161926),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0x55BDE5DD)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '已穿门进入午夜课堂',
                      style: TextStyle(color: _mint, fontSize: 14),
                    ),
                    const SizedBox(width: 12),
                    _pill(
                      key: const ValueKey('eggs-door-replay-after-arrive'),
                      label: '再看一次吹字母与进门',
                      active: true,
                      onTap: _replay,
                    ),
                  ],
                ),
              ),
            ),

          // 4. Floating glass HUD (Top bar + Bottom mode/backdrop pills)
          if (_hudVisible)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top header bar (responsive on narrow phones & landscape)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xB8141A26),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: const Color(0x28FFFFFF),
                                ),
                              ),
                              child: Text(
                                '彩蛋展厅 · ${spec.title}  —  ${spec.subtitle}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFEAF2F8),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_mode == 'door') ...[
                          _pill(
                            key: const ValueKey('eggs-door-finish-init'),
                            label: _doorSceneReady ? '初始化已完成（穿门中）' : '模拟初始化完成 → 直接进门',
                            active: _doorSceneReady,
                            accentAction: true,
                            onTap: () => setState(() => _doorSceneReady = true),
                          ),
                          const SizedBox(width: 8),
                          _pill(
                            key: const ValueKey('eggs-door-login-demo'),
                            label: _doorFastWelcome ? '体验三步登录' : '回吹字母等待态',
                            active: !_doorFastWelcome,
                            onTap: () {
                              if (_doorFastWelcome) {
                                _startDoorLoginFlowDemo();
                              } else {
                                _replay();
                              }
                            },
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (canApply) ...[
                          _pill(
                            key: const ValueKey('eggs-apply-classroom'),
                            label: isApplied ? '当前课堂已启用' : '设为课堂背景',
                            active: isApplied,
                            accentAction: true,
                            onTap: () =>
                                widget.onApplyToClassroom?.call(spec.atmosphere!),
                          ),
                          const SizedBox(width: 8),
                        ],
                        _pill(
                          key: const ValueKey('eggs-replay'),
                          label: _mode == 'snow' ? '扬雪一阵' : '重播',
                          active: false,
                          accentAction: true,
                          onTap: _replay,
                        ),
                        if (widget.onClose != null) ...[
                          const SizedBox(width: 8),
                          _pill(
                            key: const ValueKey('eggs-close'),
                            label: '返回课堂',
                            active: false,
                            onTap: widget.onClose!,
                          ),
                        ],
                      ],
                    ),
                    const Spacer(),

                    // Bottom controls: 11 mode pills + backdrop & tilt bar
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < _kGallerySpecs.length; i++) ...[
                                if (i > 0) const SizedBox(width: 6),
                                _pill(
                                  key: ValueKey('eggs-mode-${_kGallerySpecs[i].id}'),
                                  label: _kGallerySpecs[i].title,
                                  active: _mode == _kGallerySpecs[i].id,
                                  onTap: () => _selectMode(_kGallerySpecs[i].id),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_mode != 'door') ...[
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final bg in SnowEggStageBackdrop.values) ...[
                                  _pill(
                                    key: ValueKey('eggs-bg-${bg.name}'),
                                    label: bg.label,
                                    active: _backdrop == bg,
                                    onTap: () => setState(() => _backdrop = bg),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Container(
                                  height: 30,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xB8141A26),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0x28FFFFFF),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        '风向倾角',
                                        style: TextStyle(
                                          color: Color(0xFFCBD8E4),
                                          fontSize: 11.5,
                                        ),
                                      ),
                                      SizedBox(
                                        width: 110,
                                        child: SliderTheme(
                                          data: SliderTheme.of(context).copyWith(
                                            trackHeight: 2,
                                            activeTrackColor: _mint,
                                            inactiveTrackColor: Colors.white24,
                                            thumbColor: _mint,
                                            thumbShape:
                                                const RoundSliderThumbShape(
                                                  enabledThumbRadius: 5.5,
                                                ),
                                            overlayShape:
                                                SliderComponentShape.noOverlay,
                                          ),
                                          child: Slider(
                                            key: const ValueKey('eggs-tilt-slider'),
                                            min: -1.0,
                                            max: 1.0,
                                            value: _tiltX,
                                            onChanged: (v) =>
                                                setState(() => _tiltX = v),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
