// 数据模型：图库(SlideGallery) 与 图片项(GalleryImage)
// 关键设计：
//  - GalleryImage 有 order 字段（顺序号，可自由编辑/拖拽排序）
//  - sourcePath 是来源（文件管理器/分享的原始路径，仅作记录）
//  - privatePath 是导入到 app 私有目录后的路径（实际播放用这个，相册 app 扫不到）

import 'dart:convert';

class GalleryImage {
  final String id;
  String privatePath;   // app 私有目录中的文件路径（真正用来显示的）
  String? sourceName;   // 原始文件名（展示用）
  int order;            // 顺序号，越小越靠前

  GalleryImage({
    required this.id,
    required this.privatePath,
    this.sourceName,
    required this.order,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'privatePath': privatePath,
        'sourceName': sourceName,
        'order': order,
      };

  factory GalleryImage.fromJson(Map<String, dynamic> json) => GalleryImage(
        id: json['id'] as String,
        privatePath: json['privatePath'] as String,
        sourceName: json['sourceName'] as String?,
        order: json['order'] as int? ?? 0,
      );
}

class SlideGallery {
  final String id;
  String name;
  List<GalleryImage> images;
  final DateTime createdAt;
  DateTime updatedAt;

  // 播放设置（小票式连续滚动）
  double scrollSpeed;    // 滚动速度：每秒移动的像素
  bool verticalScroll;   // true=上下滚动，false=左右滚动
  int hideControlsMs;    // 播放中多少毫秒后隐藏控制界面（0=不隐藏）
  double brightness;     // 播放亮度 0.1~1.0（1.0=系统默认最亮）

  // 画面显示设置
  int fitMode;        // BoxFit 模式：0=填满裁切(无黑边) 1=完整显示(保留黑边) 2=自由缩放
  int aspectRatio;    // 固定比例：0=原始/满屏 1=16:9 2=4:3 3=1:1 4=9:16
  double freeScale;   // 自由缩放系数 0.5~3.0（fitMode=2 时生效）
  int screenOrientation; // 屏幕方向：0=竖屏 1=横屏 2=重力感应自动
  bool seamless;      // 无缝相连：图片按原始比例一张接一张紧贴排列，无黑边空隙
  bool syncSystemBrightness; // 同步控制系统全局亮度（需授权）

  SlideGallery({
    required this.id,
    required this.name,
    List<GalleryImage>? images,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.scrollSpeed = 60.0,
    this.verticalScroll = true,
    this.hideControlsMs = 3000,
    this.brightness = -1.0, // -1=跟随系统亮度（首次播放时读取）
    this.fitMode = 0,
    this.aspectRatio = 0,
    this.freeScale = 1.0,
    this.screenOrientation = 0,
    this.seamless = false,
    this.syncSystemBrightness = false,
  })  : images = images ?? <GalleryImage>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// 按 order 升序返回图片（播放/展示都用这个）
  List<GalleryImage> get sortedImages {
    final list = List<GalleryImage>.from(images);
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  /// 重排后重新编号 order = 0,1,2...
  void reorder(List<GalleryImage> newOrder) {
    images = newOrder;
    for (int i = 0; i < images.length; i++) {
      images[i].order = i;
    }
    updatedAt = DateTime.now();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'images': images.map((e) => e.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'scrollSpeed': scrollSpeed,
        'verticalScroll': verticalScroll,
        'hideControlsMs': hideControlsMs,
        'brightness': brightness,
        'fitMode': fitMode,
        'aspectRatio': aspectRatio,
        'freeScale': freeScale,
        'screenOrientation': screenOrientation,
        'seamless': seamless,
        'syncSystemBrightness': syncSystemBrightness,
      };

  factory SlideGallery.fromJson(Map<String, dynamic> json) => SlideGallery(
        id: json['id'] as String,
        name: json['name'] as String,
        images: (json['images'] as List<dynamic>?)
                ?.map((e) => GalleryImage.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            <GalleryImage>[],
        createdAt: json['createdAt'] != null
            ? DateTime.parse(json['createdAt'] as String)
            : DateTime.now(),
        updatedAt: json['updatedAt'] != null
            ? DateTime.parse(json['updatedAt'] as String)
            : DateTime.now(),
        scrollSpeed: (json['scrollSpeed'] is num)
            ? (json['scrollSpeed'] as num).toDouble()
            : 60.0,
        verticalScroll: json['verticalScroll'] ?? true,
        hideControlsMs: json['hideControlsMs'] ?? 3000,
        brightness: (json['brightness'] is num)
            ? (json['brightness'] as num).toDouble()
            : -1.0,
        fitMode: json['fitMode'] ?? 0,
        aspectRatio: json['aspectRatio'] ?? 0,
        freeScale: (json['freeScale'] is num)
            ? (json['freeScale'] as num).toDouble()
            : 1.0,
        screenOrientation: json['screenOrientation'] ?? 0,
        seamless: json['seamless'] ?? false,
        syncSystemBrightness: json['syncSystemBrightness'] ?? false,
      );
}

/// 整个 app 的持久化数据：所有图库 + 上次选中的播放图库ID集合
class AppData {
  List<SlideGallery> galleries;
  List<String> selectedPlaybackIds;
  bool showHomeCovers;   // 隐私：主页是否显示图库第一张封面

  AppData({
    List<SlideGallery>? galleries,
    List<String>? selectedPlaybackIds,
    this.showHomeCovers = true,
  })  : galleries = galleries ?? <SlideGallery>[],
        selectedPlaybackIds = selectedPlaybackIds ?? <String>[];

  Map<String, dynamic> toJson() => {
        'galleries': galleries.map((e) => e.toJson()).toList(),
        'selectedPlaybackIds': selectedPlaybackIds,
        'showHomeCovers': showHomeCovers,
      };

  factory AppData.fromJson(Map<String, dynamic> json) => AppData(
        galleries: (json['galleries'] as List<dynamic>?)
                ?.map((e) => SlideGallery.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            <SlideGallery>[],
        selectedPlaybackIds: (json['selectedPlaybackIds'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            <String>[],
        showHomeCovers: json['showHomeCovers'] ?? true,
      );
}
