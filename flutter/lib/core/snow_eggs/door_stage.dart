// Native Flutter Door Login Stage ("When words open the door") powered by the
// 100% pixel-verified SnowEggsEngine ('door' mode, verbatim port of
// snow-speaks-easter-eggs-v42.html lines 2490-3995).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'snow_eggs.dart';

/// Step state driven by AuthGate (supports New User, Returning User, and Already Logged-In).
enum DoorLoginStep {
  /// Opening sequence: letters physically push the glass doors open.
  opening,

  /// Step 1: Phone input.
  phone,

  /// Step 2: Verification code input (supports `←` back to phone).
  code,

  /// Step 3: Nickname input for new users (supports `←` back to code).
  nickname,

  /// Monument Valley clipped 3D doorway portal glide into midnight classroom.
  entering,
}

class DoorLoginStage extends StatefulWidget {
  const DoorLoginStage({
    super.key,
    required this.step,
    required this.phoneController,
    required this.codeController,
    required this.nicknameController,
    required this.phoneFocus,
    required this.codeFocus,
    required this.nicknameFocus,
    required this.onSubmitPhone,
    required this.onSubmitCode,
    required this.onSubmitNickname,
    required this.onBackFromCode,
    required this.onBackFromNickname,
    required this.onPortalArrived,
    this.returningNickname,
    this.fastWelcome = false,
    this.sceneReady = true,
    this.portalGradient,
    this.mobileLite = false,
    this.errorText = '',
    this.busy = false,
  });

  final DoorLoginStep step;
  final TextEditingController phoneController;
  final TextEditingController codeController;
  final TextEditingController nicknameController;
  final FocusNode phoneFocus;
  final FocusNode codeFocus;
  final FocusNode nicknameFocus;
  final VoidCallback onSubmitPhone;
  final VoidCallback onSubmitCode;
  final VoidCallback onSubmitNickname;
  final VoidCallback onBackFromCode;
  final VoidCallback onBackFromNickname;
  final VoidCallback onPortalArrived;
  final String? returningNickname;
  final bool fastWelcome;

  /// Whether background scene/model initialization is ready. While false, the
  /// open doorway keeps blowing colorful 3D letters outward as a living
  /// progress effect, and dives through the door immediately once true.
  final bool sceneReady;

  /// Live time-of-day classic studio gradient used inside the portal doorway
  /// and after crossing through, so entry blends seamlessly into the stage.
  final LinearGradient? portalGradient;

  /// Enables 30fps mobile pacing and lighter letter budget during 3D init.
  final bool mobileLite;
  final String errorText;
  final bool busy;

  @override
  State<DoorLoginStage> createState() => _DoorLoginStageState();
}

class _DoorLoginStageState extends State<DoorLoginStage>
    with SingleTickerProviderStateMixin {
  final SnowEggsEngine _engine = SnowEggsEngine();
  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);
  late final _DoorStagePainter _painter = _DoorStagePainter(
    engine: _engine,
    tick: _repaint,
    clock: () => _clockMs,
    onFrameObserved: _onFrameObserved,
  );

  double _clockMs = 0;
  double _frameBudgetMs = 0;
  Duration? _lastTick;
  int _lastActiveBar = 0;
  bool _arrivedFired = false;

  static String _hexColor(Color c) {
    final argb = c.toARGB32();
    final rgb = (argb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0');
    return '#$rgb';
  }

  void _syncPortalVisuals() {
    _engine.doorMobileLite = widget.mobileLite;
    final g = widget.portalGradient;
    if (g != null && g.colors.length >= 3) {
      _engine.doorPortalColors = [
        _hexColor(g.colors[0]),
        _hexColor(g.colors[1]),
        _hexColor(g.colors[2]),
      ];
      _engine.doorPortalStops =
          (g.stops != null && g.stops!.length >= 3)
          ? [g.stops![0], g.stops![1], g.stops![2]]
          : const [0.0, 0.72, 1.0];
    }
  }

  static int _barForStep(DoorLoginStep step, {required bool fastWelcome}) {
    if (fastWelcome) return 4;
    return switch (step) {
      DoorLoginStep.opening => 0,
      DoorLoginStep.phone => 1,
      DoorLoginStep.code => 2,
      DoorLoginStep.nickname => 3,
      DoorLoginStep.entering => 4,
    };
  }

  @override
  void initState() {
    super.initState();
    _engine.hostControlsSteps = true;
    _syncPortalVisuals();
    _engine.play('door');

    _engine.doorPhoneEl.onFocus = (_) => _focusLater(widget.phoneFocus);
    _engine.doorCodeEl.onFocus = (_) => _focusLater(widget.codeFocus);
    _engine.doorNickEl.onFocus = (_) => _focusLater(widget.nicknameFocus);

    widget.phoneController.addListener(_syncControllersToEngine);
    widget.codeController.addListener(_syncControllersToEngine);
    widget.nicknameController.addListener(_syncControllersToEngine);
    _syncControllersToEngine();
    _pushStepToEngine();
  }

  void _focusLater(FocusNode node) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.busy && node.canRequestFocus) {
        node.requestFocus();
      }
    });
  }

  void _syncControllersToEngine() {
    _engine.hostSyncInputs(
      phone: widget.phoneController.text,
      code: widget.codeController.text,
      nick: widget.nicknameController.text,
    );
  }

  String _portalName() {
    final ret = widget.returningNickname?.trim() ?? '';
    if (ret.isNotEmpty) return ret;
    final nick = widget.nicknameController.text.trim();
    return nick;
  }

  bool get _wantsPortalEntry =>
      widget.fastWelcome || widget.step == DoorLoginStep.entering;

  void _pushStepToEngine() {
    _syncControllersToEngine();
    _engine.hostSetStep(
      _barForStep(widget.step, fastWelcome: widget.fastWelcome),
      portalName: _portalName(),
      fastWelcome: widget.fastWelcome,
      waitingForInit: _wantsPortalEntry && !widget.sceneReady,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disabled) {
      if (_ticker.isActive) _ticker.stop();
      if (_wantsPortalEntry && widget.sceneReady) {
        SchedulerBinding.instance.addPostFrameCallback((_) => _fireArrived());
      }
    } else if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant DoorLoginStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phoneController != widget.phoneController) {
      oldWidget.phoneController.removeListener(_syncControllersToEngine);
      widget.phoneController.addListener(_syncControllersToEngine);
    }
    if (oldWidget.codeController != widget.codeController) {
      oldWidget.codeController.removeListener(_syncControllersToEngine);
      widget.codeController.addListener(_syncControllersToEngine);
    }
    if (oldWidget.nicknameController != widget.nicknameController) {
      oldWidget.nicknameController.removeListener(_syncControllersToEngine);
      widget.nicknameController.addListener(_syncControllersToEngine);
    }
    if (oldWidget.portalGradient != widget.portalGradient ||
        oldWidget.mobileLite != widget.mobileLite) {
      _syncPortalVisuals();
    }
    if (oldWidget.step != widget.step ||
        oldWidget.fastWelcome != widget.fastWelcome ||
        oldWidget.sceneReady != widget.sceneReady ||
        oldWidget.returningNickname != widget.returningNickname) {
      _pushStepToEngine();
      if ((MediaQuery.maybeDisableAnimationsOf(context) ?? false) &&
          _wantsPortalEntry &&
          widget.sceneReady) {
        SchedulerBinding.instance.addPostFrameCallback((_) => _fireArrived());
      }
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev != null) {
      final deltaMs = (elapsed - prev).inMicroseconds / 1000.0;
      _clockMs += deltaMs;
      if (widget.mobileLite) {
        _frameBudgetMs += deltaMs;
        if (_frameBudgetMs < 32.0) return;
        _frameBudgetMs = _frameBudgetMs % 32.0;
      }
    }
    _repaint.value++;
  }

  int _currentActiveBar() {
    for (var id = 1; id <= 3; id++) {
      if (_engine.activeBarHover(id) != null) return id;
    }
    return 0;
  }

  void _onFrameObserved() {
    final active = _currentActiveBar();
    final covered = _engine.isPortalCovered;
    if (covered && !_arrivedFired) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _fireArrived());
    }
    if (active != _lastActiveBar) {
      _lastActiveBar = active;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  void _fireArrived() {
    if (!mounted || _arrivedFired) return;
    _arrivedFired = true;
    widget.onPortalArrived();
  }

  void _submitBar(int id) {
    if (widget.busy) return;
    _syncControllersToEngine();
    switch (id) {
      case 1:
        widget.onSubmitPhone();
      case 2:
        widget.onSubmitCode();
      case 3:
        widget.onSubmitNickname();
    }
  }

  void _backBar(int id) {
    if (widget.busy) return;
    _syncControllersToEngine();
    if (id == 2) {
      widget.onBackFromCode();
    } else if (id == 3) {
      widget.onBackFromNickname();
    }
  }

  KeyEventResult _handleKey(int id, TextEditingController ctrl, KeyEvent event) {
    if (id <= 1 || widget.busy || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape ||
        (key == LogicalKeyboardKey.backspace && ctrl.text.isEmpty)) {
      _backBar(id);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    widget.phoneController.removeListener(_syncControllersToEngine);
    widget.codeController.removeListener(_syncControllersToEngine);
    widget.nicknameController.removeListener(_syncControllersToEngine);
    _ticker.dispose();
    _painter.disposePicture();
    _repaint.dispose();
    super.dispose();
  }

  Widget _buildInputBar({
    required int id,
    required Size stageSize,
    required double curX,
    required double curY,
    required double rotZ,
    required bool isDark,
    required bool drawStaticFrame,
  }) {
    final controller = switch (id) {
      1 => widget.phoneController,
      2 => widget.codeController,
      _ => widget.nicknameController,
    };
    final focusNode = switch (id) {
      1 => widget.phoneFocus,
      2 => widget.codeFocus,
      _ => widget.nicknameFocus,
    };
    final hint = switch (id) { 1 => '手机号', 2 => '验证码', _ => '昵称' };
    final fg = isDark ? Colors.white : const Color(0xFF111827);
    final hintCol = (isDark ? Colors.white : const Color(0xFF1C2838))
        .withValues(alpha: isDark ? 0.64 : 0.54);

    return Positioned(
      left: stageSize.width * 0.5 + curX - 122.0,
      top: stageSize.height * 0.5 + curY - 22.0,
      width: 244.0,
      height: 44.0,
      child: Transform.rotate(
        angle: rotZ * math.pi / 180.0,
        child: DecoratedBox(
          decoration: drawStaticFrame
              ? BoxDecoration(
                  border: Border.all(
                    color: isDark
                        ? const Color.fromRGBO(255, 255, 255, 0.68)
                        : const Color.fromRGBO(20, 30, 44, 0.62),
                    width: 1.0,
                  ),
                )
              : const BoxDecoration(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (id == 1)
                  const SizedBox(width: 10.0)
                else
                  GestureDetector(
                    key: ValueKey('door-back-$id'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.busy ? null : () => _backBar(id),
                    child: SizedBox(
                      width: 30.0,
                      height: 42.0,
                      child: drawStaticFrame
                          ? Center(
                              child: Text('←', style: TextStyle(color: fg, fontSize: 16)),
                            )
                          : null,
                    ),
                  ),
                Expanded(
                  child: Focus(
                    onKeyEvent: (_, event) => _handleKey(id, controller, event),
                    child: Center(
                      child: TextField(
                        key: ValueKey('door-input-$id'),
                        controller: controller,
                        focusNode: focusNode,
                        readOnly: widget.busy,
                        maxLength: id == 1 ? 13 : (id == 2 ? 6 : 16),
                        keyboardType: id == 1
                            ? TextInputType.phone
                            : (id == 2 ? TextInputType.number : TextInputType.name),
                        textInputAction: TextInputAction.done,
                        autofillHints: id == 1
                            ? const [AutofillHints.telephoneNumberNational]
                            : (id == 2
                                  ? const [AutofillHints.oneTimeCode]
                                  : const [AutofillHints.nickname]),
                        cursorColor: fg,
                        style: TextStyle(
                          color: fg,
                          fontSize: 15.0,
                          fontWeight: FontWeight.w400,
                          letterSpacing: id == 2 ? 4.0 : 0.0,
                          fontFeatures: id == 2
                              ? const [ui.FontFeature.tabularFigures()]
                              : null,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          focusedErrorBorder: InputBorder.none,
                          counterText: '',
                          contentPadding: EdgeInsets.zero,
                          hintText: hint,
                          hintStyle: TextStyle(
                            color: hintCol,
                            fontSize: 15.0,
                            fontWeight: FontWeight.w400,
                            letterSpacing: 2.0,
                          ),
                        ),
                        onSubmitted: (_) => _submitBar(id),
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  key: ValueKey('door-go-$id'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.busy ? null : () => _submitBar(id),
                  child: SizedBox(
                    width: 30.0,
                    height: 42.0,
                    child: drawStaticFrame
                        ? Center(
                            child: Text('→', style: TextStyle(color: fg, fontSize: 16)),
                          )
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _painter.disabled = disabled;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 844.0,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 390.0,
        );
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.fastWelcome && widget.sceneReady ? _fireArrived : null,
          child: ListenableBuilder(
            listenable: _repaint,
            builder: (context, _) {
              final isDark = _engine.isDoorDark;
              final gradient = isDark
                  ? (widget.portalGradient ??
                        const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xFF161926),
                            Color(0xFF242636),
                            Color(0xFF2E2C38),
                          ],
                          stops: [0.0, 0.68, 1.0],
                        ))
                  : const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFFF3F5F9),
                        Color(0xFFFFFFFF),
                        Color(0xFFEDF1F7),
                      ],
                      stops: [0.0, 0.52, 1.0],
                    );

              int activeId = 0;
              ({double curX, double curY, double rotZ}) hover = (
                curX: 0.0,
                curY: 0.0,
                rotZ: 0.0,
              );
              if (disabled) {
                activeId = switch (widget.step) {
                  DoorLoginStep.phone => 1,
                  DoorLoginStep.code => 2,
                  DoorLoginStep.nickname => 3,
                  _ => 0,
                };
              } else {
                for (var id = 1; id <= 3; id++) {
                  final h = _engine.activeBarHover(id);
                  if (h != null) {
                    activeId = id;
                    hover = h;
                    break;
                  }
                }
              }

              return DecoratedBox(
                decoration: BoxDecoration(gradient: gradient),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _painter,
                          size: Size.infinite,
                        ),
                      ),
                    ),
                    if (activeId >= 1 && activeId <= 3)
                      _buildInputBar(
                        id: activeId,
                        stageSize: size,
                        curX: hover.curX,
                        curY: hover.curY,
                        rotZ: hover.rotZ,
                        isDark: isDark,
                        drawStaticFrame: disabled,
                      ),
                    if (widget.errorText.isNotEmpty)
                      Positioned(
                        left: 24.0,
                        right: 24.0,
                        top: size.height * 0.5 + 32.0,
                        child: IgnorePointer(
                          child: Text(
                            widget.errorText,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFFFFB4AB)
                                  : const Color(0xFFB3261E),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _DoorStagePainter extends CustomPainter {
  _DoorStagePainter({
    required this.engine,
    required this.tick,
    required this.clock,
    required this.onFrameObserved,
  }) : super(repaint: tick);

  final SnowEggsEngine engine;
  final ValueNotifier<int> tick;
  final double Function() clock;
  final VoidCallback onFrameObserved;
  bool disabled = false;
  int _painted = -1;
  ui.Picture? _last;

  /// White-box test hooks used by step_trial_auth_test.dart & widgets_contract_test.dart.
  List<Object> get assembleShards => engine.dRibbons;
  String get doorPhase => engine.dPhase;
  bool get waitingForInit => engine.isWaitingForInit;
  int get airLetterCount => engine.dAir.length;

  void disposePicture() {
    _last?.dispose();
    _last = null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (disabled || size.width <= 0 || size.height <= 0) return;
    if (engine.W != size.width || engine.H != size.height) {
      engine.resize(size.width, size.height);
    }
    if (_painted != tick.value || _last == null) {
      _painted = tick.value;
      final rec = ui.PictureRecorder();
      engine.frame(ui.Canvas(rec), clock());
      _last?.dispose();
      _last = rec.endRecording();
      onFrameObserved();
    }
    canvas.drawPicture(_last!);
  }

  @override
  bool shouldRepaint(_DoorStagePainter oldDelegate) => false;
}
