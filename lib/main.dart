import 'package:flutter/material.dart';
import 'storage_service.dart';
import 'gallery_repository.dart';
import 'import_service.dart';
import 'home_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await StorageService.create();
  final repo = GalleryRepository(storage);
  final importer = ImportService(storage);
  runApp(MyApp(repo: repo, importer: importer));
}

class MyApp extends StatelessWidget {
  final GalleryRepository repo;
  final ImportService importer;
  const MyApp({super.key, required this.repo, required this.importer});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '无限幻灯片',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: HomePage(repo: repo, importer: importer),
    );
  }
}
