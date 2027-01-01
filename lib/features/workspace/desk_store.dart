import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class DeskStore {
  DeskStore(Directory root, String vault)
    : file = File(
        p.join(
          root.path,
          'workspace-${sha256.convert(utf8.encode(vault))}.json',
        ),
      );
  final File file;
  static Future<Directory> directory() => getApplicationSupportDirectory();
  Future<Map<String, Object?>> read() async {
    if (!await file.exists()) return {};
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, Object?>) {
      throw const FormatException('workspace');
    }
    return value;
  }

  Future<void> _pending = Future.value();
  Future<void> write(Map<String, Object> data) {
    final text = jsonEncode(data);
    final next = _pending.then((_) async {
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(text, flush: true);
      await temp.rename(file.path);
    });
    _pending = next.catchError((Object _) {});
    return next;
  }
}
