// 小票打印机式无缝连续滚动播放器
// - 无缝相连模式：图片按原始宽高比一张接一张紧贴排列，无黑边空隙
// - 普通模式：填满裁切 / 完整留黑边 / 自由缩放 + 固定比例
// - 屏幕方向：竖屏 / 横屏 / 重力感应；速度、亮度可调、保持亮屏、控制栏定时隐藏
// - 设置 UI：底部紧凑条(≤1/3屏) + 二级设置页容纳全部选项

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PlayerSettings {
  final double scrollSpeed;
  final bool verticalScroll;
  final int hideControlsMs;
  final double brightness;
  final int fitMode;
  final int aspectRatio;
  final double freeScale;
  final int screenOrientation;
  final bool seamless;
  final bool syncSystemBrightness;

  PlayerSettings({
    required this.scrollSpeed,
    required this.verticalScroll,
    required this.hideControlsMs,
    required this.brightness,
    required this.fitMode,
    required this.aspectRatio,
    required this.freeScale,
    required this.screenOrientation,
    required this.seamless,
    required this.syncSystemBrightness,
  });
}

class InfiniteSlidesViewer extends StatefulWidget {
  final List<String> mediaPaths;
  final double scrollSpeed;
  final bool verticalScroll;
  final int hideControlsMs;
  final double brightness;
  final int fitMode;
  final int aspectRatio;
  final double freeScale;
  final int screenOrientation;
  final bool seamless;
  final bool syncSystemBrightness;
  final ValueChanged<PlayerSettings>? onSettingsChanged;

  const InfiniteSlidesViewer({
    super.key,
    required this.mediaPaths,
    this.scrollSpeed = 60.0,
    this.verticalScroll = true,
    this.hideControlsMs = 3000,
    this.brightness = -1.0,
    this.fitMode = 0,
    this.aspectRatio = 0,
    this.freeScale = 1.0,
    this.screenOrientation = 0,
    this.seamless = false,
    this.syncSystemBrightness = false,
    this.onSettingsChanged,
  });

  @override
  State<InfiniteSlidesViewer> createState() => _InfiniteSlidesViewerState();
}

class _InfiniteSlidesViewerState extends State<InfiniteSlidesViewer>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _channel = MethodChannel('com.infiniteslides.fileio');

  late AnimationController _controller;
  Timer? _hideTimer;
  bool _showControls = true;
  bool _playing = true;

  late double _speed;
  late bool _vertical;
  late int _hideMs;
  late double _brightness;
  late int _fitMode;
  late int _aspectRatio;
  late double _freeScale;
  late int _orientation;
  late bool _seamless;
  late bool _syncSys;

  double _pinchBase = 1.0;
  late List<double> _ratios;

  @override
  void initState() {
    super.initState();
    _speed = widget.scrollSpeed;
    _vertical = widget.verticalScroll;
    _hideMs = widget.hideControlsMs;
    _brightness = widget.brightness;
    _fitMode = widget.fitMode;
    _aspectRatio = widget.aspectRatio;
    _freeScale = widget.freeScale;
    _orientation = widget.screenOrientation;
    _seamless = widget.seamless;
    _syncSys = widget.syncSystemBrightness;
    _ratios = List<double>.filled(widget.mediaPaths.length, 1.0);

    _controller = AnimationController(vsync: this, upperBound: 1.0);
    _applyDuration();
    _controller.repeat();

    _applyOrientation();
    _channel.invokeMethod('keepScreenOn', {'on': true});
    _initBrightness();
    if (_seamless) _preloadRatios();
    _armHide();
  }

  int get _count => widget.mediaPaths.length;

  void _applyDuration() {
    final n = _count <= 0 ? 1 : _count;
    final pxPerCell = 800.0;
    final secondsPerCell = pxPerCell / (_speed <= 0 ? 1 : _speed);
    _controller.duration = Duration(
      milliseconds: (secondsPerCell * n * 1000).round().clamp(200, 3600000),
    );
  }

  void _initBrightness() async {
    double b = _brightness;
    if (b < 0) {
      try {
        final v = await _channel.invokeMethod<double>('getSystemBrightness');
        b = (v ?? 1.0).clamp(0.01, 1.0);
      } catch (_) {
        b = 1.0;
      }
      _brightness = b;
      if (mounted) setState(() {});
    }
    _applyBrightness();
  }

  void _applyBrightness() {
    _channel.invokeMethod('setBrightness', {
      'value': _brightness.clamp(0.01, 1.0),
      'syncSystem': _syncSys,
    });
  }

  void _preloadRatios() {
    for (int i = 0; i < widget.mediaPaths.length; i++) {
      final provider = FileImage(File(widget.mediaPaths[i]));
      final stream = provider.resolve(const ImageConfiguration());
      late ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        if (!mounted) return;
        final w = info.image.width;
        final h = info.image.height;
        if (w > 0 && h > 0) {
          setState(() => _ratios[i] = w / h);
        }
        stream.removeListener(listener);
      }, onError: (_, __) {
        stream.removeListener(listener);
      });
      stream.addListener(listener);
    }
  }

  void _applyOrientation() {
    List<DeviceOrientation> o;
    if (_orientation == 1) {
      o = [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];
    } else if (_orientation == 2) {
      o = [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ];
    } else {
      o = [DeviceOrientation.portraitUp];
    }
    SystemChrome.setPreferredOrientations(o);
  }

  void _armHide() {
    _hideTimer?.cancel();
    if (_hideMs <= 0) {
      if (mounted && !_showControls) setState(() => _showControls = true);
      return;
    }
    _hideTimer = Timer(Duration(milliseconds: _hideMs), () {
      if (mounted) setState(() => _showControls = false);
    });
  }

  void _wake() {
    if (!mounted) return;
    setState(() => _showControls = true);
    _armHide();
  }

  void _togglePlay() {
    setState(() => _playing = !_playing);
    if (_playing) _controller.repeat(); else _controller.stop();
    _wake();
  }

  void _notify() {
    widget.onSettingsChanged?.call(PlayerSettings(
      scrollSpeed: _speed,
      verticalScroll: _vertical,
      hideControlsMs: _hideMs,
      brightness: _brightness,
      fitMode: _fitMode,
      aspectRatio: _aspectRatio,
      freeScale: _freeScale,
      screenOrientation: _orientation,
      seamless: _seamless,
      syncSystemBrightness: _syncSys,
    ));
  }

  void _switchDirection(bool vertical) {
    setState(() => _vertical = vertical);
    _wake();
    _notify();
  }

  void _setSpeed(double v) {
    setState(() => _speed = v);
    _applyDuration();
    if (_playing) _controller.repeat();
    _notify();
  }

  void _setBrightness(double v) {
    setState(() => _brightness = v);
    _applyBrightness();
    _notify();
  }

  void _setHideMs(int ms) {
    setState(() => _hideMs = ms);
    _armHide();
    _notify();
  }

  void _setFitMode(int v) {
    setState(() => _fitMode = v);
    if (v != 2) _freeScale = 1.0;
    _wake();
    _notify();
  }

  void _setAspect(int v) {
    setState(() => _aspectRatio = v);
    _wake();
    _notify();
  }

  void _setFreeScale(double v) {
    setState(() {
      _freeScale = v.clamp(0.5, 3.0).toDouble();
      _fitMode = 2;
    });
    _wake();
    _notify();
  }

  void _setOrientation(int v) {
    setState(() => _orientation = v);
    _applyOrientation();
    _wake();
    _notify();
  }

  void _setSeamless(bool v) {
    setState(() => _seamless = v);
    if (v && _ratios.every((r) => r == 1.0)) _preloadRatios();
    _wake();
    _notify();
  }

  void _setSyncSys(bool v) async {
    if (v) {
      final can = await _channel.invokeMethod<bool>('canWriteSettings') ?? false;
      if (!can) {
        await _channel.invokeMethod('openWriteSettings');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('请在系统设置中开启本应用的"修改系统设置"权限，返回后即可同步控制手机亮度')),
          );
        }
      }
    }
    setState(() => _syncSys = v);
    _applyBrightness();
    _notify();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller.dispose();
    _channel.invokeMethod('restoreBrightness');
    _channel.invokeMethod('keepScreenOn', {'on': false});
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  double _aspectValue() {
    switch (_aspectRatio) {
      case 1: return 16 / 9;
      case 2: return 4 / 3;
      case 3: return 1.0;
      case 4: return 9 / 16;
      default: return 0;
    }
  }

  Widget _buildImage(int realIndex, double cellW, double cellH) {
    final path = widget.mediaPaths[realIndex];
    double fw = cellW, fh = cellH;
    final ar = _aspectValue();
    if (ar > 0) {
      final cellAr = cellW / cellH;
      if (cellAr > ar) { fh = cellH; fw = cellH * ar; }
      else { fw = cellW; fh = cellW / ar; }
    }
    final error = Center(
      child: Icon(Icons.broken_image, size: 40, color: Colors.white24),
    );

    if (_fitMode == 2) {
      final scaled = Transform.scale(
        scale: _freeScale,
        alignment: Alignment.center,
        child: SizedBox(
          width: fw, height: fh,
          child: Image.file(File(path), fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => error),
        ),
      );
      return Center(child: ClipRect(child: SizedBox(width: fw, height: fh, child: scaled)));
    }
    final fit = _fitMode == 0 ? BoxFit.cover : BoxFit.contain;
    return Center(
      child: SizedBox(
        width: fw, height: fh,
        child: Image.file(File(path), fit: fit, errorBuilder: (_, __, ___) => error),
      ),
    );
  }

  Widget _buildSeamlessStrip(BoxConstraints constraints) {
    final n = _count;
    if (n == 0) {
      return const Center(child: Icon(Icons.photo_library, color: Colors.white30, size: 64));
    }
    final viewport = _vertical ? constraints.maxHeight : constraints.maxWidth;
    final cross = _vertical ? constraints.maxWidth : constraints.maxHeight;

    final cells = List<double>.generate(n, (i) {
      final r = _ratios[i];
      final len = _vertical ? cross / r : cross * r;
      return len.clamp(1.0, 100000.0);
    });
    final total = cells.fold<double>(0.0, (a, b) => a + b);
    if (total <= 0) return const SizedBox();

    final offset = _controller.value * total;
    int k = 0;
    double acc = 0.0;
    while (k < n - 1 && acc + cells[k] <= offset) {
      acc += cells[k];
      k++;
    }
    final within = offset - acc;

    final children = <Widget>[];
    double pos = -within;
    int t = 0;
    while (pos < viewport && t < n + 3) {
      final real = ((k + t) % n + n) % n;
      final len = cells[real];
      if (pos + len > 0) {
        children.add(
          Positioned(
            top: _vertical ? pos : 0,
            left: _vertical ? 0 : pos,
            width: _vertical ? cross : len,
            height: _vertical ? len : cross,
            child: Image.file(
              File(widget.mediaPaths[real]),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(color: Colors.black),
            ),
          ),
        );
      }
      pos += len;
      t++;
    }
    return Stack(children: children);
  }

  Widget _buildStrip(BoxConstraints constraints) {
    if (_seamless) return _buildSeamlessStrip(constraints);
    final n = _count;
    if (n == 0) {
      return const Center(child: Icon(Icons.photo_library, color: Colors.white30, size: 64));
    }
    final viewport = _vertical ? constraints.maxHeight : constraints.maxWidth;
    final cell = viewport;
    final total = cell * n;
    final offset = _controller.value * total;
    final startK = (offset / cell).floor();
    final visibleCount = (viewport / cell).ceil() + 2;
    final cellW = _vertical ? constraints.maxWidth : cell;
    final cellH = _vertical ? cell : constraints.maxHeight;

    final children = <Widget>[];
    for (int k = startK; k <= startK + visibleCount; k++) {
      final pos = k * cell - offset;
      if (pos + cell <= 0 || pos >= viewport) continue;
      final real = ((k % n) + n) % n;
      children.add(
        Positioned(
          top: _vertical ? pos : 0,
          left: _vertical ? 0 : pos,
          width: cellW,
          height: cellH,
          child: _buildImage(real, cellW, cellH),
        ),
      );
    }
    return Stack(children: children);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _wake,
              onScaleStart: (_) => _pinchBase = _freeScale,
              onScaleUpdate: (d) {
                if (!_seamless && d.scale != 1.0) {
                  _setFreeScale((_pinchBase * d.scale).clamp(0.5, 3.0).toDouble());
                }
              },
              onPanUpdate: (d) {
                final n = _count <= 0 ? 1 : _count;
                final delta = _vertical ? d.delta.dy : d.delta.dx;
                final cell = 800.0;
                final frac = (-delta / cell) / n;
                double v = (_controller.value + frac) % 1.0;
                if (v < 0) v += 1.0;
                _controller.value = v;
                _wake();
              },
              child: LayoutBuilder(builder: (context, constraints) {
                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) => _buildStrip(constraints),
                );
              }),
            ),
          ),

          AnimatedOpacity(
            opacity: _showControls ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !_showControls,
              child: Align(
                alignment: Alignment.topCenter,
                child: SafeArea(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black.withOpacity(0.7), Colors.transparent],
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        ),
                        const Expanded(
                          child: Text('连续播放',
                              style: TextStyle(color: Colors.white, fontSize: 16),
                              textAlign: TextAlign.center),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 底部紧凑控制条：高度远小于 1/3 屏
          AnimatedOpacity(
            opacity: _showControls ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !_showControls,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  child: Container(
                    color: const Color(0xAA000000),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          icon: Icon(_playing ? Icons.pause : Icons.play_arrow,
                              color: Colors.white, size: 30),
                          onPressed: _togglePlay,
                          tooltip: _playing ? '暂停' : '播放',
                        ),
                        IconButton(
                          icon: const Icon(Icons.tune, color: Colors.white, size: 28),
                          onPressed: _openSettings,
                          tooltip: '播放设置',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PlayerSettingsPage(
          speed: _speed, vertical: _vertical, hideMs: _hideMs, brightness: _brightness,
          fitMode: _fitMode, aspectRatio: _aspectRatio, freeScale: _freeScale,
          orientation: _orientation, seamless: _seamless, syncSys: _syncSys,
          onSpeed: _setSpeed, onDirection: _switchDirection, onHide: _setHideMs,
          onBrightness: _setBrightness, onFit: _setFitMode, onAspect: _setAspect,
          onScale: _setFreeScale, onOrientation: _setOrientation,
          onSeamless: _setSeamless, onSyncSys: _setSyncSys,
        ),
      ),
    );
  }
}

/// 二级播放设置页：本地维护值副本，点击即时高亮 + 回调应用
class _PlayerSettingsPage extends StatefulWidget {
  final double speed;
  final bool vertical;
  final int hideMs;
  final double brightness;
  final int fitMode;
  final int aspectRatio;
  final double freeScale;
  final int orientation;
  final bool seamless;
  final bool syncSys;
  final ValueChanged<double> onSpeed;
  final ValueChanged<bool> onDirection;
  final ValueChanged<int> onHide;
  final ValueChanged<double> onBrightness;
  final ValueChanged<int> onFit;
  final ValueChanged<int> onAspect;
  final ValueChanged<double> onScale;
  final ValueChanged<int> onOrientation;
  final ValueChanged<bool> onSeamless;
  final ValueChanged<bool> onSyncSys;

  const _PlayerSettingsPage({
    required this.speed, required this.vertical, required this.hideMs,
    required this.brightness, required this.fitMode, required this.aspectRatio,
    required this.freeScale, required this.orientation, required this.seamless,
    required this.syncSys, required this.onSpeed, required this.onDirection,
    required this.onHide, required this.onBrightness, required this.onFit,
    required this.onAspect, required this.onScale, required this.onOrientation,
    required this.onSeamless, required this.onSyncSys,
  });

  @override
  State<_PlayerSettingsPage> createState() => _PlayerSettingsPageState();
}

class _PlayerSettingsPageState extends State<_PlayerSettingsPage> {
  late double speed;
  late bool vertical;
  late int hideMs;
  late double brightness;
  late int fitMode;
  late int aspectRatio;
  late double freeScale;
  late int orientation;
  late bool seamless;
  late bool syncSys;

  @override
  void initState() {
    super.initState();
    speed = widget.speed;
    vertical = widget.vertical;
    hideMs = widget.hideMs;
    brightness = widget.brightness;
    fitMode = widget.fitMode;
    aspectRatio = widget.aspectRatio;
    freeScale = widget.freeScale;
    orientation = widget.orientation;
    seamless = widget.seamless;
    syncSys = widget.syncSys;
  }

  void _speed(double v) { setState(() => speed = v); widget.onSpeed(v); }
  void _direction(bool v) { setState(() => vertical = v); widget.onDirection(v); }
  void _hide(int v) { setState(() => hideMs = v); widget.onHide(v); }
  void _brightness(double v) { setState(() => brightness = v); widget.onBrightness(v); }
  void _fit(int v) { setState(() => fitMode = v); if (v != 2) freeScale = 1.0; widget.onFit(v); }
  void _aspect(int v) { setState(() => aspectRatio = v); widget.onAspect(v); }
  void _scale(double v) { setState(() { freeScale = v; fitMode = 2; }); widget.onScale(v); }
  void _orientation(int v) { setState(() => orientation = v); widget.onOrientation(v); }
  void _seamless(bool v) { setState(() => seamless = v); widget.onSeamless(v); }
  void _sync(bool v) { setState(() => syncSys = v); widget.onSyncSys(v); }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Text(t, style: const TextStyle(fontSize: 14, color: Colors.teal, fontWeight: FontWeight.bold)),
      );

  Widget _seg(List<String> labels, List<bool> active, List<VoidCallback> taps) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: List.generate(labels.length, (i) {
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: SizedBox(
                height: 38,
                child: ElevatedButton(
                  style: ButtonStyle(
                    backgroundColor: MaterialStateProperty.all(
                        active[i] ? Colors.teal : Colors.grey.shade300),
                    foregroundColor: MaterialStateProperty.all(
                        active[i] ? Colors.white : Colors.black87),
                    padding: MaterialStateProperty.all(const EdgeInsets.symmetric(horizontal: 4)),
                    minimumSize: MaterialStateProperty.all(const Size(0, 38)),
                  ),
                  onPressed: taps[i],
                  child: Text(labels[i], style: const TextStyle(fontSize: 12), textAlign: TextAlign.center),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _slider(IconData icon, String title, double value, double min, double max,
      ValueChanged<double> onChanged, {String suffix = ''}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          Icon(icon, color: Colors.teal, size: 22),
          const SizedBox(width: 8),
          SizedBox(width: 36, child: Text(title, style: const TextStyle(fontSize: 14))),
          Expanded(child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged)),
          if (suffix.isNotEmpty)
            SizedBox(width: 44, child: Text(suffix,
                style: const TextStyle(fontSize: 12, color: Colors.grey), textAlign: TextAlign.right)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('播放设置')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _label('排列方式'),
          SwitchListTile(
            secondary: const Icon(Icons.view_agenda),
            title: const Text('图片无缝相连'),
            subtitle: const Text('按图片原始比例一张接一张紧贴滚动，消除图片之间的黑边空隙'),
            value: seamless,
            onChanged: _seamless,
          ),
          _label('滚动方向'),
          _seg(['上下', '左右'], [vertical, !vertical], [
            () => _direction(true), () => _direction(false),
          ]),
          _label('控制栏自动隐藏'),
          _seg(['不隐藏', '2秒', '3秒', '5秒', '10秒'],
            [hideMs == 0, hideMs == 2000, hideMs == 3000, hideMs == 5000, hideMs == 10000],
            [
              () => _hide(0), () => _hide(2000), () => _hide(3000),
              () => _hide(5000), () => _hide(10000),
            ]),
          _label('屏幕方向'),
          _seg(['竖屏', '横屏', '重力感应'],
            [orientation == 0, orientation == 1, orientation == 2],
            [
              () => _orientation(0), () => _orientation(1), () => _orientation(2),
            ]),
          _label('画面模式（黑边）'),
          _seg(['填满·无黑边', '完整·留黑边', '自由缩放'],
            [fitMode == 0, fitMode == 1, fitMode == 2],
            [
              () => _fit(0), () => _fit(1), () => _fit(2),
            ]),
          _label('固定比例'),
          _seg(['原始', '16:9', '4:3', '1:1', '9:16'],
            [aspectRatio == 0, aspectRatio == 1, aspectRatio == 2, aspectRatio == 3, aspectRatio == 4],
            [
              () => _aspect(0), () => _aspect(1), () => _aspect(2),
              () => _aspect(3), () => _aspect(4),
            ]),
          _label('播放速度'),
          _slider(Icons.speed, '速度', speed, 10, 300, _speed, suffix: '${speed.round()}'),
          _label('亮度（越往右越亮）'),
          _slider(Icons.brightness_6, '亮度', brightness, 0.01, 1.0, _brightness,
              suffix: '${(brightness * 100).round()}%'),
          SwitchListTile(
            secondary: const Icon(Icons.brightness_5),
            title: const Text('同步控制手机系统亮度'),
            subtitle: const Text('开启后同时改变手机全局亮度，需要授予"修改系统设置"权限'),
            value: syncSys,
            onChanged: _sync,
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '提示：无缝相连与画面模式/固定比例互斥——开启无缝相连后按图片原始比例排列；'
              '如需裁切填满或固定比例，请关闭无缝相连后再选择对应画面模式。',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
