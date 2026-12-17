// 存储服务：
//  1) 图库元数据持久化（shared_preferences 存 JSON）
//  2) 图片导入到 app 私有目录（关键：相册 app 扫描不到）
//
// 为什么相册 app 看不到：
//  - getApplicationDocumentsDirectory() 在 Android 上指向 /data/data/<包名>/app_flutter
//    属于应用沙箱私有目录，MediaStore 和所有相册 app（含国产）都无权扫描。
//  - 额外写一个 .nomedia 空文件，双保险阻止媒体扫描器收录。
//  - 导入时把源图片「复制」进私有目录（不移动源文件，避免破坏用户在别处的原图）。

import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

class StorageService {
  static const String _dataKey = 'infinite_slides_appdata_v1';
  final SharedPreferences _prefs;
  final String _privateMediaDir;

  StorageService(this._prefs, this._privateMediaDir);

  static Future<StorageService> create() async {
    final prefs = await SharedPreferences.getInstance();
    final docs = await getApplicationDocumentsDirectory();
    final mediaDir = Directory('${docs.path}/gallery_media');
    if (!await mediaDir.exists()) {
      await mediaDir.create(recursive: true);
    }
    // 写 .nomedia：任何媒体扫描器（系统相册/国产相册）都会跳过该目录
    final nomedia = File('${mediaDir.path}/.nomedia');
    if (!await nomedia.exists()) {
      await nomedia.create();
    }
    return StorageService(prefs, mediaDir.path);
  }

  String get mediaDir => _privateMediaDir;

  // ---------- 元数据 ----------
  AppData loadData() {
    final raw = _prefs.getString(_dataKey);
    if (raw == null || raw.isEmpty) return AppData();
    try {
      return AppData.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return AppData();
    }
  }

  Future<void> saveData(AppData data) async {
    await _prefs.setString(_dataKey, jsonEncode(data.toJson()));
  }

  // ---------- 图片文件 ----------
  /// 把来源文件复制到私有目录，返回新的私有路径。
  /// [bytes] 优先使用字节（SAF content:// 场景）；否则用 [sourcePath] 文件复制。
  Future<String> importImage({
    required String id,
    String? sourcePath,
    List<int>? bytes,
    String? extension,
  }) async {
    final ext = extension ?? _extFromPath(sourcePath ?? '') ?? '.jpg';
    final target = File('$_privateMediaDir/$id$ext');
    if (bytes != null) {
      await target.writeAsBytes(bytes);
    } else if (sourcePath != null) {
      final src = File(sourcePath);
      if (await src.exists()) {
        await src.copy(target.path);
      }
    }
    return target.path;
  }

  /// 删除私有目录中的图片文件
  Future<void> deleteImageFile(String privatePath) async {
    try {
      final f = File(privatePath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  String? _extFromPath(String path) {
    final name = path.split(Platform.pathSeparator).last.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot == -1 || dot == name.length - 1) return null;
    return name.substring(dot).toLowerCase();
  }
}
