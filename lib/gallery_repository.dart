// 图库仓库：图库的增删改、图片排序/删除、多选播放 全部业务逻辑
import 'dart:io';
import 'models.dart';
import 'storage_service.dart';

class GalleryRepository {
  final StorageService storage;
  AppData _data;

  GalleryRepository(this.storage) : _data = storage.loadData();

  AppData get data => _data;
  List<SlideGallery> get galleries => _data.galleries;

  void _persist() => storage.saveData(_data);

  SlideGallery createGallery(String name) {
    final g = SlideGallery(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.trim().isEmpty ? '未命名图库' : name.trim(),
    );
    _data.galleries.insert(0, g);
    _persist();
    return g;
  }

  void renameGallery(String id, String newName) {
    final g = _find(id);
    if (g == null) return;
    g.name = newName.trim().isEmpty ? g.name : newName.trim();
    g.updatedAt = DateTime.now();
    _persist();
  }

  /// 删除整个图库：同时删除其私有目录图片文件
  Future<void> deleteGallery(String id) async {
    final g = _find(id);
    if (g == null) return;
    for (final img in g.images) {
      await storage.deleteImageFile(img.privatePath);
    }
    _data.galleries.removeWhere((e) => e.id == id);
    _data.selectedPlaybackIds.remove(id);
    _persist();
  }

  /// 向图库追加图片（已带 order）
  void addImages(String galleryId, List<GalleryImage> images) {
    final g = _find(galleryId);
    if (g == null) return;
    int order = g.images.isEmpty
        ? 0
        : g.images.map((e) => e.order).reduce((a, b) => a > b ? a : b) + 1;
    for (final img in images) {
      img.order = order++;
      g.images.add(img);
    }
    g.updatedAt = DateTime.now();
    _persist();
  }

  /// 删除图库内指定图片（支持多张），同时删物理文件，然后重排 order
  Future<void> deleteImages(String galleryId, List<String> imageIds) async {
    final g = _find(galleryId);
    if (g == null) return;
    final toDelete = g.images.where((e) => imageIds.contains(e.id)).toList();
    for (final img in toDelete) {
      await storage.deleteImageFile(img.privatePath);
    }
    g.images.removeWhere((e) => imageIds.contains(e.id));
    final sorted = g.sortedImages;
    g.reorder(sorted); // 重新编号 0..n
    _persist();
  }

  /// 拖拽排序后保存新顺序（newOrder 是完整的有序列表）
  void saveOrder(String galleryId, List<GalleryImage> newOrder) {
    final g = _find(galleryId);
    if (g == null) return;
    g.reorder(newOrder);
    _persist();
  }

  /// 手动改某一张的顺序号：把它移动到 targetOrder 位置，其余顺延
  void moveImageTo(String galleryId, String imageId, int targetOrder) {
    final g = _find(galleryId);
    if (g == null) return;
    final list = g.sortedImages;
    final from = list.indexWhere((e) => e.id == imageId);
    if (from < 0) return;
    final item = list.removeAt(from);
    final to = targetOrder.clamp(0, list.length);
    list.insert(to, item);
    g.reorder(list);
    _persist();
  }

  /// 更新图库播放设置（小票式连续滚动）
  void updateSettings(
    String id, {
    double? scrollSpeed,
    bool? verticalScroll,
    int? hideControlsMs,
    double? brightness,
    int? fitMode,
    int? aspectRatio,
    double? freeScale,
    int? screenOrientation,
    bool? seamless,
    bool? syncSystemBrightness,
  }) {
    final g = _find(id);
    if (g == null) return;
    if (scrollSpeed != null) g.scrollSpeed = scrollSpeed;
    if (verticalScroll != null) g.verticalScroll = verticalScroll;
    if (hideControlsMs != null) g.hideControlsMs = hideControlsMs;
    if (brightness != null) g.brightness = brightness;
    if (fitMode != null) g.fitMode = fitMode;
    if (aspectRatio != null) g.aspectRatio = aspectRatio;
    if (freeScale != null) g.freeScale = freeScale;
    if (screenOrientation != null) g.screenOrientation = screenOrientation;
    if (seamless != null) g.seamless = seamless;
    if (syncSystemBrightness != null) g.syncSystemBrightness = syncSystemBrightness;
    _persist();
  }

  /// 全局设置：主页是否显示图库封面（隐私）
  void setShowHomeCovers(bool value) {
    _data.showHomeCovers = value;
    _persist();
  }

  // ---- 多选播放 ----
  bool isSelectedForPlayback(String id) => _data.selectedPlaybackIds.contains(id);

  void togglePlaybackSelection(String id) {
    if (_data.selectedPlaybackIds.contains(id)) {
      _data.selectedPlaybackIds.remove(id);
    } else {
      _data.selectedPlaybackIds.add(id);
    }
    _persist();
  }

  void setPlaybackSelection(List<String> ids) {
    _data.selectedPlaybackIds = ids;
    _persist();
  }

  /// 获取将被播放的所有图片：按选中图库顺序，每个图库内部按 order
  /// 若一个都没选，默认播放所有图库
  List<String> getPlaybackPaths() {
    List<SlideGallery> chosen;
    if (_data.selectedPlaybackIds.isEmpty) {
      chosen = _data.galleries;
    } else {
      chosen = _data.selectedPlaybackIds
          .map((id) => _find(id))
          .whereType<SlideGallery>()
          .toList();
    }
    final paths = <String>[];
    for (final g in chosen) {
      for (final img in g.sortedImages) {
        if (File(img.privatePath).existsSync()) paths.add(img.privatePath);
      }
    }
    return paths;
  }

  SlideGallery? _find(String id) {
    try {
      return _data.galleries.firstWhere((e) => e.id == id);
    } catch (_) {
      return null;
    }
  }
}
