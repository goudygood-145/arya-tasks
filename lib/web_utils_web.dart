import 'dart:convert';
import 'dart:js_interop';

@JS('eval')
external JSAny? _jsEval(JSString code);

void syncWebDocumentDirection(bool isRtl, String lang) {
  try {
    final dir = isRtl ? 'rtl' : 'ltr';
    final l = lang == 'en' ? 'en' : 'fa';
    _jsEval(
      'document.documentElement.setAttribute("dir","$dir");document.documentElement.setAttribute("lang","$l");'
          .toJS,
    );
  } catch (_) {}
}

void requestWebNotificationPermission() {
  try {
    _jsEval(
      'if (typeof Notification !== "undefined" && Notification.permission === "default") { Notification.requestPermission(); }'
          .toJS,
    );
  } catch (_) {}
}

void showWebBrowserNotification(String title, String body) {
  try {
    final safeTitle = title
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"')
        .replaceAll('\n', ' ');
    final safeBody = body
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"')
        .replaceAll('\n', ' ');
    _jsEval(
      'if (typeof Notification !== "undefined" && Notification.permission === "granted") { new Notification("$safeTitle", { body: "$safeBody" }); }'
          .toJS,
    );
  } catch (_) {}
}

void reloadWebPage() {
  try {
    _jsEval(
      'if (typeof caches !== "undefined") { caches.keys().then(function(names){ return Promise.all(names.map(function(n){ return caches.delete(n); })); }).finally(function(){ window.location.reload(); }); } else { window.location.reload(); }'
          .toJS,
    );
  } catch (_) {}
}

Future<bool> exportCsvFile(String fileName, String csvContent) async {
  try {
    final b64 = base64Encode(utf8.encode('\uFEFF$csvContent'));
    final safeName = fileName
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll("'", '');
    _jsEval('''
      (function(){
        var bin = atob("$b64");
        var bytes = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
        var blob = new Blob([bytes], {type: "text/csv;charset=utf-8;"});
        var url = URL.createObjectURL(blob);
        var a = document.createElement("a");
        a.href = url;
        a.download = "$safeName";
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        setTimeout(function(){ URL.revokeObjectURL(url); }, 1000);
      })();
    '''.toJS);
    return true;
  } catch (_) {
    return false;
  }
}
