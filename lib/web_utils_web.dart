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
