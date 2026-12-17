// 导入服务：支持两条路径
//  A) 文件管理器/相册多选（SAF ACTION_OPEN_DOCUMENT）：Kotlin 直接把图片流式写入
//     app 私有目录，只返回文件名列表 —— 避免多张大图字节整批过 MethodChannel 导致 OOM 闪退。
//  B) 外部 app 分享（SEND / SEND_MULTIPLE / VIEW / 相册/微信分享）：字节量小，走 readBytes。

import 'dart:typed_data';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:flutter/services.dart';
import 'models.dart';
import 'storage_service.dart';

class ImportService {
  final StorageService storage;
  final MethodChannel _channel = const MethodChannel('com.infiniteslides.fileio');

  ImportService(this.storage);

  // ---------- 路径 A：系统选择器（流式，防闪退） ----------

  /// 调起系统文件选择器，Kotlin 把选中的图片直接写入私有目录，
  /// 返回这些文件的「文件名」列表。文件已在私有目录，相册 app 扫不到。
  Future<List<String>> pickFileNames() async {
    try {
      final data = await _channel.invokeMethod('pickImagesToDir', {
        'targetDir': storage.mediaDir,
        'prefix': DateTime.now().microsecondsSinceEpoch.toString(),
      });
      if (data == null) return <String>[];
      return (data as List).map((e) => e.toString()).toList();
    } on PlatformException catch (e) {
      throw Exception('无法打开图片选择器：${e.message}');
    } catch (e) {
      throw Exception('导入失败：$e');
    }
  }

  /// 把「已在私有目录的文件名」包装成 GalleryImage，无需再复制字节。
  List<GalleryImage> wrapFiles({
    required List<String> fileNames,
    required int startOrder,
  }) {
    final result = <GalleryImage>[];
    for (int i = 0; i < fileNames.length; i++) {
      final name = fileNames[i];
      final id = DateTime.now().microsecondsSinceEpoch.toString() + '_$i';
      result.add(GalleryImage(
        id: id,
        privatePath: '${storage.mediaDir}/$name',
        sourceName: name,
        order: startOrder + i,
      ));
    }
    return result;
  }

  Future<List<String>> pickFromFileManager() => pickFileNames();
  Future<List<String>> pickFromGallery() => pickFileNames();

  // ---------- 路径 B：分享导入（字节量小） ----------

  /// 从字节导入一批图片到私有目录，生成 GalleryImage（带顺序号）
  Future<List<GalleryImage>> importBytes({
    required List<Uint8List> byteList,
    required List<String?> names,
    required int startOrder,
  }) async {
    final result = <GalleryImage>[];
    for (int i = 0; i < byteList.length; i++) {
      final id = DateTime.now().microsecondsSinceEpoch.toString() + '_$i';
      String ext = _guessExt(names[i]);
      final privatePath = await storage.importImage(
        id: id,
        bytes: byteList[i],
        extension: ext,
      );
      result.add(GalleryImage(
        id: id,
        privatePath: privatePath,
        sourceName: names[i],
        order: startOrder + i,
      ));
    }
    return result;
  }

  /// 读取 content:// 或 file:// 字节（通过原生，单张/分享用）
  Future<Uint8List?> readBytes(String uri) async {
    try {
      final data = await _channel.invokeMethod<List<dynamic>>('readBytesFromUri', {'uri': uri});
      if (data == null) return null;
      return Uint8List.fromList(data.cast<int>());
    } catch (_) {
      return null;
    }
  }

  /// 读取本 app 自身 intent（VIEW / SEND）里的图片 uri
  Future<List<String>> readSharedFromIntent() async {
    try {
      final data = await _channel.invokeMethod<List<dynamic>>('getSharedFromIntent');
      return data?.cast<String>() ?? <String>[];
    } catch (_) {
      return <String>[];
    }
  }

  /// 分享插件的初始媒体（app 被分享冷启动）
  Future<List<Uint8List>> readInitialSharedBytes() async {
    final medias = await ReceiveSharingIntent.getInitialMedia();
    return _mediasToBytes(medias);
  }

  /// 分享插件的持续媒体流（app 已在前台时被分享）
  Stream<List<Uint8List>> sharedMediaStream() async* {
    await for (final medias in ReceiveSharingIntent.getMediaStream()) {
      yield await _mediasToBytes(medias);
    }
  }

  Future<List<Uint8List>> _mediasToBytes(List<SharedMediaFile> medias) async {
    final out = <Uint8List>[];
    for (final m in medias) {
      final b = await readBytes(m.path);
      if (b != null) out.add(b);
    }
    return out;
  }

  String _guessExt(String? name) {
    if (name == null) return '.jpg';
    final lower = name.toLowerCase();
    for (final ext in ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic']) {
      if (lower.endsWith(ext)) return ext;
    }
    return '.jpg';
  }
}
