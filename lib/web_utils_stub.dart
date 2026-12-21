import 'dart:convert';
import 'dart:io';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

void syncWebDocumentDirection(bool isRtl, String lang) {}
void requestWebNotificationPermission() {}
void showWebBrowserNotification(String title, String body) {}
void reloadWebPage() {}

Future<bool> exportCsvFile(String fileName, String csvContent) async {
  try {
    final dir = await getTemporaryDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final file = File('${dir.path}/$safeName');
    await file.writeAsBytes(utf8.encode('\uFEFF$csvContent'), flush: true);
    await OpenFilex.open(file.path);
    return true;
  } catch (_) {
    return false;
  }
}
