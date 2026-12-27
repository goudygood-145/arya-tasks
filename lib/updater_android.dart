import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';
import 'env_config.dart';

const int currentBuildNumber =
    int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 0);
String get versionJsonUrl => EnvConfig.versionJsonUrl;
    'https://kvkgyrifhqiukgjkojyx.supabase.co/storage/v1/object/public/app-releases/version.json';

bool _updateDismissedThisSession = false;
bool _updateDialogOpen = false;

Future<Directory> _getUpdatesDir() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/updates');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

// پاکسازی خودکار فایل‌های آپدیتِ نسخه‌های قدیمی
Future<void> _cleanupOldApks(int keepBuild) async {
  try {
    final tempDir = await getTemporaryDirectory();
    final oldTemp = File('${tempDir.path}/ha_tasks_update.apk');
    if (await oldTemp.exists()) await oldTemp.delete();

    final dir = await _getUpdatesDir();
    final reg = RegExp(r'^ha_tasks_v(\d+)\.apk(\.part)?$');
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final match = reg.firstMatch(name);
      if (match != null) {
        final ver = int.tryParse(match.group(1) ?? '0') ?? 0;
        if (ver <= currentBuildNumber || (keepBuild > 0 && ver != keepBuild)) {
          await entity.delete();
        }
      }
    }
  } catch (_) {}
}

Future<void> checkForAndroidUpdate(BuildContext context) async {
  if (!Platform.isAndroid) return;
  if (_updateDismissedThisSession || _updateDialogOpen) return;

  if (currentBuildNumber <= 0) {
    await _cleanupOldApks(0);
    return;
  }

  try {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    final req = await client.getUrl(
      Uri.parse('$versionJsonUrl?t=${DateTime.now().millisecondsSinceEpoch}'),
    );
    final resp = await req.close().timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) {
      client.close();
      return;
    }

    final body = await resp.transform(utf8.decoder).join();
    client.close();

    final data = jsonDecode(body);
    final remoteBuild = (data['build'] as num?)?.toInt() ?? 0;
    final apkUrl = (data['apk_url'] as String?) ?? '';
    final releaseNotes = (data['notes'] ?? '').toString().trim();

    await _cleanupOldApks(remoteBuild);

    if (remoteBuild <= currentBuildNumber || apkUrl.isEmpty) return;
    if (!context.mounted) return;

    await _showUpdateDialog(context, remoteBuild, apkUrl, releaseNotes);
  } catch (_) {}
}

Future<void> _showUpdateDialog(
  BuildContext context,
  int remoteBuild,
  String apkUrl,
  String releaseNotes,
) async {
  if (_updateDialogOpen) return;
  _updateDialogOpen = true;

  try {
    final dir = await _getUpdatesDir();
    final finalFile = File('${dir.path}/ha_tasks_v$remoteBuild.apk');
    final partFile = File('${dir.path}/ha_tasks_v$remoteBuild.apk.part');

    bool alreadyDownloaded =
        await finalFile.exists() && await finalFile.length() > 1024 * 1024;
    int existingPartBytes = (!alreadyDownloaded && await partFile.exists())
        ? await partFile.length()
        : 0;

    if (!context.mounted) return;

    bool downloading = false;
    double progress = alreadyDownloaded ? 1.0 : 0.0;
    String? statusText;
    String? errorText;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> openInBrowser() async {
            final sep = apkUrl.contains('?') ? '&' : '?';
            final uri = Uri.parse(
                '$apkUrl${sep}t=${DateTime.now().millisecondsSinceEpoch}');
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }

          Future<bool> ensureInstallPermission() async {
            final installPerm = await Permission.requestInstallPackages.status;
            if (!installPerm.isGranted) {
              final reqRes = await Permission.requestInstallPackages.request();
              if (!reqRes.isGranted) {
                if (ctx.mounted) {
                  setD(() {
                    downloading = false;
                    errorText = tr(
                      'لطفاً اجازه «نصب برنامه‌های ناشناس» را برای H.A. Tasks فعال کنید و دوباره تلاش کنید.',
                      'Please allow "Install unknown apps" for H.A. Tasks and try again.',
                    );
                  });
                }
                return false;
              }
            }
            return true;
          }

          Future<void> launchInstaller() async {
            if (!await ensureInstallPermission()) return;
            final openRes = await OpenFilex.open(
              finalFile.path,
              type: 'application/vnd.android.package-archive',
            );
            if (openRes.type == ResultType.done) {
              if (ctx.mounted) Navigator.pop(ctx);
            } else if (ctx.mounted) {
              setD(() {
                downloading = false;
                errorText =
                    '${tr('گوشی اجازه باز کردن نصب‌کننده را نداد:', 'Installer could not open:')} ${openRes.message}';
              });
            }
          }

          Future<void> startDownloadAndInstall() async {
            if (alreadyDownloaded && await finalFile.exists()) {
              await launchInstaller();
              return;
            }

            setD(() {
              downloading = true;
              errorText = null;
              statusText = existingPartBytes > 0
                  ? tr('در حال ادامه دانلود...', 'Resuming download...')
                  : tr('در حال اتصال به سرور...', 'Connecting...');
            });

            if (!await ensureInstallPermission()) return;

            HttpClient? client;
            IOSink? sink;
            try {
              int startByte =
                  await partFile.exists() ? await partFile.length() : 0;

              client = HttpClient();
              final req = await client.getUrl(Uri.parse(apkUrl));
              if (startByte > 0) {
                req.headers.add(HttpHeaders.rangeHeader, 'bytes=$startByte-');
              }
              final resp = await req.close();

              if (resp.statusCode == 416 && startByte > 1024 * 1024) {
                client.close();
                await partFile.rename(finalFile.path);
                alreadyDownloaded = true;
                await launchInstaller();
                return;
              }

              bool isResumed = resp.statusCode == 206;
              if (resp.statusCode != 200 && !isResumed) {
                throw 'HTTP ${resp.statusCode}';
              }

              if (!isResumed) {
                startByte = 0;
              }

              final contentLen = resp.contentLength;
              final totalBytes =
                  contentLen > 0 ? (startByte + contentLen) : -1;
              int receivedBytes = startByte;

              sink = partFile.openWrite(
                mode: isResumed ? FileMode.append : FileMode.write,
              );

              await for (final chunk in resp) {
                sink.add(chunk);
                receivedBytes += chunk.length;
                existingPartBytes = receivedBytes;
                if (totalBytes > 0 && ctx.mounted) {
                  setD(() {
                    progress = (receivedBytes / totalBytes).clamp(0.0, 1.0);
                    statusText =
                        '${tr('در حال دانلود:', 'Downloading:')} ${toPersianDigits((progress * 100).round().toString())}٪ (${formatBytes(receivedBytes)} / ${formatBytes(totalBytes)})';
                  });
                }
              }
              await sink.flush();
              await sink.close();
              sink = null;
              client.close();

              if (await finalFile.exists()) await finalFile.delete();
              await partFile.rename(finalFile.path);
              alreadyDownloaded = true;

              await launchInstaller();
            } catch (e) {
              try {
                await sink?.flush();
                await sink?.close();
              } catch (_) {}
              client?.close();
              if (ctx.mounted) {
                setD(() {
                  downloading = false;
                  errorText =
                      '${tr('دانلود متوقف شد (در تلاش بعدی از همین‌جا ادامه می‌یابد):', 'Download paused (will resume next time):')} $e';
                });
              }
            }
          }

          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.system_update_rounded,
                    color: Color(0xFF16A34A)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('نسخه جدید H.A. Tasks آماده است',
                        'New H.A. Tasks Update Ready'),
                    style: const TextStyle(fontSize: 15.5),
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'به‌روزرسانی جدیدی با بهبودها و امکانات تازه منتشر شده است. می‌توانید همین الان دانلود و نصب کنید یا بعداً انجام دهید.',
                        'A new update with improvements and new features is available. You can update now or later.',
                      ),
                      style: const TextStyle(fontSize: 12.5, height: 1.55),
                    ),
                    if (releaseNotes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        tr('تغییرات این نسخه:', 'What\'s new:'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withAlpha(140),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          releaseNotes,
                          style: const TextStyle(fontSize: 12.5, height: 1.6),
                        ),
                      ),
                    ],
                    if (alreadyDownloaded && !downloading) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Icon(Icons.check_circle_rounded,
                              color: Color(0xFF16A34A), size: 18),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              tr('فایل آپدیت قبلاً دانلود شده و آماده نصب فوری است.',
                                  'Update file already downloaded and ready to install.'),
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF16A34A),
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ] else if (existingPartBytes > 0 && !downloading) ...[
                      const SizedBox(height: 12),
                      Text(
                        tr(
                          'بخشی از فایل (${formatBytes(existingPartBytes)}) قبلاً دانلود شده و از ادامه آن دانلود می‌شود.',
                          'Partially downloaded (${formatBytes(existingPartBytes)}); will resume.',
                        ),
                        style:
                            const TextStyle(fontSize: 11.5, color: Colors.blue),
                      ),
                    ],
                    if (downloading) ...[
                      const SizedBox(height: 16),
                      LinearProgressIndicator(
                        value: progress > 0 ? progress : null,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        statusText ?? tr('در حال دانلود...', 'Downloading...'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ],
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        style:
                            const TextStyle(color: Colors.red, fontSize: 11.5),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: openInBrowser,
                        icon:
                            const Icon(Icons.open_in_browser_rounded, size: 18),
                        label: Text(tr('دانلود مستقیم از مرورگر',
                            'Download in Browser')),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              if (!downloading)
                TextButton(
                  onPressed: () {
                    _updateDismissedThisSession = true;
                    Navigator.pop(ctx);
                  },
                  child: Text(tr('بعداً', 'Later')),
                ),
              FilledButton.icon(
                onPressed: downloading ? null : startDownloadAndInstall,
                icon: Icon(
                  alreadyDownloaded
                      ? Icons.install_mobile_rounded
                      : Icons.download_rounded,
                ),
                label: Text(
                  downloading
                      ? tr('لطفاً صبر کنید...', 'Please wait...')
                      : (alreadyDownloaded
                          ? tr('نصب نسخه دانلودشده', 'Install Now')
                          : (existingPartBytes > 0
                              ? tr('ادامه دانلود و نصب', 'Resume & Install')
                              : tr('به‌روزرسانی الان', 'Update Now'))),
                ),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    _updateDialogOpen = false;
  }
}
