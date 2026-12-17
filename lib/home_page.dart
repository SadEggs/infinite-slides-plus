// 主页：多图库管理 + 多选播放 + 多选删除 + 隐私封面 + 外部分享导入处理
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models.dart';
import 'storage_service.dart';
import 'gallery_repository.dart';
import 'import_service.dart';
import 'gallery_detail.dart';
import 'infinite_slides_viewer.dart';
import 'settings_page.dart';

// 两种互斥的多选模式（Dart 2.17 不支持类内 enum，放顶层）
enum _Mode { none, delete, play }

class HomePage extends StatefulWidget {
  final GalleryRepository repo;
  final ImportService importer;
  const HomePage({super.key, required this.repo, required this.importer});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const MethodChannel _channel = MethodChannel('com.infiniteslides.fileio');

  // 两种互斥的多选模式：none / 删除图库 / 选择播放
  _Mode _mode = _Mode.none;
  final Set<String> _deleteSelected = {};

  @override
  void initState() {
    super.initState();
    _handleIncomingIntents();
  }

  /// 处理外部分享/VIEW：本 app intent + 分享插件
  void _handleIncomingIntents() async {
    final uris = await widget.importer.readSharedFromIntent();
    if (uris.isNotEmpty) {
      final bytes = <Uint8List>[];
      for (final u in uris) {
        final b = await widget.importer.readBytes(u);
        if (b != null) bytes.add(b);
      }
      if (bytes.isNotEmpty && mounted) _promptImportShared(bytes);
    }
    final initial = await widget.importer.readInitialSharedBytes();
    if (initial.isNotEmpty && mounted) _promptImportShared(initial);

    widget.importer.sharedMediaStream().listen((bytes) {
      if (bytes.isNotEmpty && mounted) _promptImportShared(bytes);
    });
  }

  void _promptImportShared(List<Uint8List> bytes) {
    final galleries = widget.repo.galleries;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('收到 ${bytes.length} 张图片'),
        content: galleries.isEmpty
            ? const Text('还没有图库，请先新建一个图库来接收。')
            : SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: galleries.length,
                  itemBuilder: (_, i) {
                    final g = galleries[i];
                    return ListTile(
                      title: Text(g.name),
                      subtitle: Text('${g.images.length} 张'),
                      onTap: () async {
                        final imgs = await widget.importer.importBytes(
                          byteList: bytes,
                          names: List.filled(bytes.length, null),
                          startOrder: g.images.isEmpty
                              ? 0
                              : g.images.map((e) => e.order).reduce((a, b) => a > b ? a : b) + 1,
                        );
                        widget.repo.addImages(g.id, imgs);
                        Navigator.pop(ctx);
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('已导入 ${imgs.length} 张到「${g.name}」')),
                        );
                      },
                    );
                  },
                ),
              ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        ],
      ),
    );
  }

  void _createGallery() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建图库'),
        content: TextField(controller: ctrl, autofocus: true,
            decoration: const InputDecoration(hintText: '例如：家庭照片')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              widget.repo.createGallery(ctrl.text);
              Navigator.pop(ctx);
              setState(() {});
            },
            child: const Text('创建'),
          ),
        ],
      ),
    );
  }

  /// 长按图库卡片：重命名
  void _renameGallery(SlideGallery g) {
    final ctrl = TextEditingController(text: g.name);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名图库'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入新的名称'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              widget.repo.renameGallery(g.id, ctrl.text);
              Navigator.pop(ctx);
              setState(() {});
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  void _toggleMode(_Mode m) {
    setState(() {
      _mode = (_mode == m) ? _Mode.none : m;
      _deleteSelected.clear();
    });
  }

  void _toggleDelete(String id) {
    setState(() {
      if (_deleteSelected.contains(id)) _deleteSelected.remove(id);
      else _deleteSelected.add(id);
    });
  }

  void _deleteSelectedGalleries() async {
    if (_deleteSelected.isEmpty) return;
    final n = _deleteSelected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除选中的 $n 个图库？'),
        content: const Text('会同时删除这些图库及其导入的副本图片，原图不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok == true) {
      for (final id in _deleteSelected.toList()) {
        await widget.repo.deleteGallery(id);
      }
      _deleteSelected.clear();
      setState(() => _mode = _Mode.none);
    }
  }

  void _startPlayback() {
    final paths = widget.repo.getPlaybackPaths();
    if (paths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有可播放的图片，请先导入')),
      );
      return;
    }
    double speed = 60.0;
    bool vertical = true;
    int hideMs = 3000;
    double brightness = -1.0;
    int fitMode = 0;
    int aspectRatio = 0;
    double freeScale = 1.0;
    int orientation = 0;
    bool seamless = false;
    bool syncSys = false;
    final ids = widget.repo.data.selectedPlaybackIds;
    if (ids.isNotEmpty) {
      final first = widget.repo.galleries.firstWhere(
        (g) => g.id == ids.first,
        orElse: () => widget.repo.galleries.first,
      );
      speed = first.scrollSpeed;
      vertical = first.verticalScroll;
      hideMs = first.hideControlsMs;
      brightness = first.brightness;
      fitMode = first.fitMode;
      aspectRatio = first.aspectRatio;
      freeScale = first.freeScale;
      orientation = first.screenOrientation;
      seamless = first.seamless;
      syncSys = first.syncSystemBrightness;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InfiniteSlidesViewer(
          mediaPaths: paths,
          scrollSpeed: speed,
          verticalScroll: vertical,
          hideControlsMs: hideMs,
          brightness: brightness,
          fitMode: fitMode,
          aspectRatio: aspectRatio,
          freeScale: freeScale,
          screenOrientation: orientation,
          seamless: seamless,
          syncSystemBrightness: syncSys,
        ),
      ),
    ).then((_) => setState(() {}));
  }

  void _openDetail(SlideGallery g) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GalleryDetailPage(
          repo: widget.repo,
          galleryId: g.id,
          importer: widget.importer,
        ),
      ),
    ).then((_) => setState(() {}));
  }

  @override
  Widget build(BuildContext context) {
    final galleries = widget.repo.galleries;
    final showCovers = widget.repo.data.showHomeCovers;
    final selectedCount = widget.repo.data.selectedPlaybackIds.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('无限幻灯片'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: '个人设置',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SettingsPage(
                  repo: widget.repo,
                  mediaDir: widget.repo.storage.mediaDir,
                ),
              ),
            ).then((_) => setState(() {})),
          ),
          IconButton(
            icon: Icon(_mode == _Mode.play ? Icons.done : Icons.playlist_play),
            tooltip: '选择要播放的图库',
            color: _mode == _Mode.play ? Colors.yellow : null,
            onPressed: () => _toggleMode(_Mode.play),
          ),
          IconButton(
            icon: Icon(_mode == _Mode.delete ? Icons.close : Icons.delete_sweep),
            tooltip: '多选删除图库',
            color: _mode == _Mode.delete ? Colors.red : null,
            onPressed: () => _toggleMode(_Mode.delete),
          ),
        ],
      ),
      body: galleries.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.photo_library_outlined, size: 72, color: Colors.grey),
                  const SizedBox(height: 16),
                  const Text('还没有图库', style: TextStyle(fontSize: 18)),
                  const SizedBox(height: 6),
                  const Text('新建一个图库，然后从文件管理器/相册导入图片',
                      style: TextStyle(color: Colors.grey, fontSize: 13)),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: _createGallery,
                    icon: const Icon(Icons.add),
                    label: const Text('新建图库'),
                  ),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: galleries.length + 1,
              itemBuilder: (context, index) {
                if (index == galleries.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        '导入的图片存于应用私有目录，不会出现在手机相册app中',
                        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                      ),
                    ),
                  );
                }
                final g = galleries[index];
                // 隐私：主页封面可选关闭，默认显示第一张
                Widget cover = Container(
                  width: 72, height: 72, color: Colors.grey.shade200,
                  child: const Icon(Icons.photo_library),
                );
                if (showCovers && g.sortedImages.isNotEmpty) {
                  cover = Image.file(
                    File(g.sortedImages.first.privatePath),
                    width: 72, height: 72, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 72, height: 72, color: Colors.grey.shade200,
                      child: const Icon(Icons.image),
                    ),
                  );
                }
                final markingMode = _mode != _Mode.none;
                final marked = _mode == _Mode.delete
                    ? _deleteSelected.contains(g.id)
                    : widget.repo.isSelectedForPlayback(g.id);

                return Card(
                  child: ListTile(
                    leading: markingMode
                        ? Checkbox(
                            value: marked,
                            onChanged: (_) {
                              if (_mode == _Mode.delete) _toggleDelete(g.id);
                              else setState(() => widget.repo.togglePlaybackSelection(g.id));
                            },
                          )
                        : cover,
                    title: Text(g.name),
                    subtitle: Text('${g.images.length} 张 · ${g.verticalScroll ? "上下" : "左右"}滚动'),
                    trailing: markingMode
                        ? null
                        : const Icon(Icons.chevron_right),
                    onTap: () {
                      if (_mode == _Mode.delete) {
                        _toggleDelete(g.id);
                      } else if (_mode == _Mode.play) {
                        setState(() => widget.repo.togglePlaybackSelection(g.id));
                      } else {
                        _openDetail(g);
                      }
                    },
                    onLongPress: () {
                      if (_mode == _Mode.none) _renameGallery(g);
                    },
                  ),
                );
              },
            ),
      floatingActionButton: _mode == _Mode.delete
          ? FloatingActionButton.extended(
              onPressed: _deleteSelectedGalleries,
              icon: const Icon(Icons.delete),
              label: Text('删除选中(${_deleteSelected.length})'),
              backgroundColor: Colors.red,
            )
          : _mode == _Mode.play
              ? FloatingActionButton.extended(
                  onPressed: _startPlayback,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(selectedCount == 0 ? '播放全部' : '播放选中($selectedCount)'),
                )
              : FloatingActionButton(
                  onPressed: _createGallery,
                  child: const Icon(Icons.add),
                  tooltip: '新建图库',
                ),
    );
  }
}
