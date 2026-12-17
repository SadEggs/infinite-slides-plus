// 图库详情页：播放 / 查看 / 长按拖动排序 / 多选删除图片 / 导入更多 / 改顺序号
import 'dart:io';
import 'package:flutter/material.dart';
import 'models.dart';
import 'gallery_repository.dart';
import 'import_service.dart';
import 'infinite_slides_viewer.dart';

class GalleryDetailPage extends StatefulWidget {
  final GalleryRepository repo;
  final String galleryId;
  final ImportService importer;
  const GalleryDetailPage({
    super.key,
    required this.repo,
    required this.galleryId,
    required this.importer,
  });

  @override
  State<GalleryDetailPage> createState() => _GalleryDetailPageState();
}

class _GalleryDetailPageState extends State<GalleryDetailPage> {
  bool _selectMode = false;
  bool _sortMode = false;
  final Set<String> _selected = {};

  SlideGallery? get _gallery {
    try {
      return widget.repo.galleries.firstWhere((g) => g.id == widget.galleryId);
    } catch (_) {
      return null;
    }
  }

  void _refresh() => setState(() {});

  /// 播放当前图库
  void _playCurrent() {
    final g = _gallery;
    if (g == null) return;
    final paths = g.sortedImages
        .where((img) => File(img.privatePath).existsSync())
        .map((img) => img.privatePath)
        .toList();
    if (paths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该图库还没有可播放的图片')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InfiniteSlidesViewer(
          mediaPaths: paths,
          scrollSpeed: g.scrollSpeed,
          verticalScroll: g.verticalScroll,
          hideControlsMs: g.hideControlsMs,
          brightness: g.brightness,
          fitMode: g.fitMode,
          aspectRatio: g.aspectRatio,
          freeScale: g.freeScale,
          screenOrientation: g.screenOrientation,
          seamless: g.seamless,
          syncSystemBrightness: g.syncSystemBrightness,
          onSettingsChanged: (s) {
            widget.repo.updateSettings(
              g.id,
              scrollSpeed: s.scrollSpeed,
              verticalScroll: s.verticalScroll,
              hideControlsMs: s.hideControlsMs,
              brightness: s.brightness,
              fitMode: s.fitMode,
              aspectRatio: s.aspectRatio,
              freeScale: s.freeScale,
              screenOrientation: s.screenOrientation,
              seamless: s.seamless,
              syncSystemBrightness: s.syncSystemBrightness,
            );
          },
        ),
      ),
    ).then((_) => _refresh());
  }

  /// 导入入口菜单
  void _showImportMenu() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.folder_open),
              title: const Text('从文件管理器选择'),
              subtitle: const Text('支持 MT / ES / 系统文件管理器等任意app'),
              onTap: () {
                Navigator.pop(context);
                _importFileNames(widget.importer.pickFromFileManager());
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('从相册 / 图库 app 选择'),
              subtitle: const Text('系统相册或国产相册app'),
              onTap: () {
                Navigator.pop(context);
                _importFileNames(widget.importer.pickFromGallery());
              },
            ),
            const ListTile(
              leading: Icon(Icons.share),
              title: Text('或在文件管理器/相册中点"分享"→选本app'),
              subtitle: Text('也可直接把图片"打开方式"选为无限幻灯片'),
            ),
          ],
        ),
      ),
    );
  }

  /// 流式导入：Kotlin 已把图片写入私有目录，这里只做元数据登记
  Future<void> _importFileNames(Future<List<String>> future) async {
    try {
      final fileNames = await future;
      if (fileNames.isEmpty) return;
      final g = _gallery;
      if (g == null) return;
      final imgs = widget.importer.wrapFiles(
        fileNames: fileNames,
        startOrder: g.images.isEmpty
            ? 0
            : g.images.map((e) => e.order).reduce((a, b) => a > b ? a : b) + 1,
      );
      widget.repo.addImages(g.id, imgs);
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导入 ${imgs.length} 张（已存入私有目录，不会出现在相册）')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    }
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selected.contains(id)) _selected.remove(id); else _selected.add(id);
    });
  }

  void _deleteSelected() async {
    final g = _gallery;
    if (g == null || _selected.isEmpty) return;
    final n = _selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除选中的 $n 张？'),
        content: const Text('将同时删除已导入的副本，原图不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.repo.deleteImages(g.id, _selected.toList());
      _selected.clear();
      _selectMode = false;
      _refresh();
    }
  }

  void _editOrder(GalleryImage img, int currentOrder, int maxOrder) {
    final ctrl = TextEditingController(text: '${currentOrder + 1}');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置顺序号'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: '顺序号（1 ~ ${maxOrder + 1}）'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              final n = int.tryParse(ctrl.text) ?? (currentOrder + 1);
              widget.repo.moveImageTo(widget.galleryId, img.id, (n - 1).clamp(0, maxOrder));
              Navigator.pop(ctx);
              _refresh();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _onReorder(int oldIndex, int newIndex) {
    final g = _gallery;
    if (g == null) return;
    final list = g.sortedImages;
    if (oldIndex < newIndex) newIndex -= 1;
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    widget.repo.saveOrder(g.id, list);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final g = _gallery;
    if (g == null) {
      return Scaffold(appBar: AppBar(title: const Text('图库不存在')),
          body: const Center(child: Text('图库已被删除')));
    }
    final images = g.sortedImages;

    return Scaffold(
      appBar: AppBar(
        title: Text(g.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_photo_alternate),
            tooltip: '导入图片',
            onPressed: _showImportMenu,
          ),
          IconButton(
            icon: Icon(Icons.sort_by_alpha, color: _sortMode ? Colors.yellow : null),
            tooltip: '拖动排序',
            onPressed: () {
              setState(() {
                _sortMode = !_sortMode;
                if (_sortMode) _selectMode = false;
                _selected.clear();
              });
            },
          ),
          IconButton(
            icon: Icon(_selectMode ? Icons.close : Icons.checklist,
                color: _selectMode ? Colors.red : null),
            tooltip: '多选删除图片',
            onPressed: () {
              setState(() {
                _selectMode = !_selectMode;
                if (_selectMode) _sortMode = false;
                _selected.clear();
              });
            },
          ),
        ],
      ),
      body: images.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.photo_library_outlined, size: 64, color: Colors.grey),
                  const SizedBox(height: 12),
                  const Text('还没有图片，点右上角导入'),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _showImportMenu,
                    icon: const Icon(Icons.add),
                    label: const Text('导入图片'),
                  ),
                ],
              ),
            )
          : (_sortMode
              ? ReorderableListView.builder(
                  itemCount: images.length,
                  onReorder: _onReorder,
                  itemBuilder: (context, index) {
                    final img = images[index];
                    return ListTile(
                      key: ValueKey(img.id),
                      leading: const Icon(Icons.drag_handle),
                      title: Text(img.sourceName ?? '图片 ${index + 1}',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('顺序号 ${index + 1}（长按拖动调整）'),
                    );
                  },
                )
              : ListView.builder(
                  itemCount: images.length,
                  itemBuilder: (context, index) {
                    final img = images[index];
                    final selected = _selected.contains(img.id);
                    return ListTile(
                      key: ValueKey(img.id),
                      leading: _selectMode
                          ? Checkbox(value: selected, onChanged: (_) => _toggleSelect(img.id))
                          : SizedBox(
                              width: 56, height: 56,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.file(
                                  File(img.privatePath),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.image),
                                ),
                              ),
                            ),
                      title: Text(img.sourceName ?? '图片 ${index + 1}',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('顺序号 ${index + 1}'),
                      trailing: _selectMode
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.numbers),
                              tooltip: '改顺序号',
                              onPressed: () => _editOrder(img, index, images.length - 1),
                            ),
                      onTap: () {
                        if (_selectMode) _toggleSelect(img.id);
                      },
                      onLongPress: () {
                        if (_selectMode) _toggleSelect(img.id);
                      },
                    );
                  },
                )),
      bottomNavigationBar: _selectMode && _selected.isNotEmpty
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ElevatedButton.icon(
                  onPressed: _deleteSelected,
                  icon: const Icon(Icons.delete),
                  label: Text('删除选中 ${_selected.length} 张'),
                  style: ButtonStyle(
                    backgroundColor: MaterialStateProperty.all(Colors.red),
                  ),
                ),
              ),
            )
          : null,
      floatingActionButton: (!_selectMode && !_sortMode)
          ? FloatingActionButton(
              onPressed: _playCurrent,
              child: const Icon(Icons.play_arrow, size: 32),
              tooltip: '播放本图库',
              backgroundColor: Colors.teal,
            )
          : null,
    );
  }
}
