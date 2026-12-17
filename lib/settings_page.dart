// 个人设置页：隐私功能（主页是否显示图库封面）、默认播放设置
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'gallery_repository.dart';

class SettingsPage extends StatefulWidget {
  final GalleryRepository repo;
  final String mediaDir;
  const SettingsPage({super.key, required this.repo, required this.mediaDir});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    final showCovers = widget.repo.data.showHomeCovers;
    return Scaffold(
      appBar: AppBar(title: const Text('个人设置')),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('隐私', style: TextStyle(fontSize: 15, color: Colors.indigo)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.visibility_off),
            title: const Text('主页显示图库封面'),
            subtitle: const Text(
              '关闭后，主页图库只显示名称与数量，不显示第一张图片（保护隐私）',
            ),
            value: showCovers,
            onChanged: (v) {
              setState(() => widget.repo.setShowHomeCovers(v));
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('存储位置', style: TextStyle(fontSize: 15, color: Colors.indigo)),
          ),
          ListTile(
            leading: const Icon(Icons.folder_special),
            title: const Text('导入图片的实际存放目录'),
            subtitle: Text(widget.mediaDir, style: const TextStyle(fontSize: 12)),
            trailing: IconButton(
              icon: const Icon(Icons.copy, size: 20),
              tooltip: '复制路径',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: widget.mediaDir));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('路径已复制到剪贴板')),
                );
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              '该目录位于应用私有沙箱内，普通文件管理器无法访问（需 root）；'
              '正因如此，任何相册 app 都扫描不到。查看/导出图片请使用本 app。',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('说明', style: TextStyle(fontSize: 15, color: Colors.indigo)),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              '导入的照片会被复制到应用私有目录并标记 .nomedia，'
              '系统相册与国产相册 app 均无法扫描到，原图仍留在原处。',
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
