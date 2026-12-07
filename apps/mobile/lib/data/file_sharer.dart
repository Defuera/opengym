import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the phone's share sheet with a text file. Behind an interface, so
/// tests never call the plugin.
abstract class FileSharer {
  Future<void> shareTextFile({required String name, required String content});
}

/// Does nothing. The default in tests.
class NoFileSharer implements FileSharer {
  const NoFileSharer();

  @override
  Future<void> shareTextFile({required String name, required String content}) async {}
}

/// The real sharer: writes the file (UTF-8) to the temporary folder, then
/// shares it. The only file that imports `share_plus` and `path_provider`.
class DeviceFileSharer implements FileSharer {
  @override
  Future<void> shareTextFile({required String name, required String content}) async {
    final Directory dir = await getTemporaryDirectory();
    final File f = File('${dir.path}/$name');
    await f.writeAsString(content, flush: true);
    await SharePlus.instance.share(ShareParams(files: <XFile>[XFile(f.path, mimeType: 'text/csv')], subject: name));
  }
}
