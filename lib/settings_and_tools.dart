import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core.dart';
import 'web_utils_stub.dart'
    if (dart.library.js_interop) 'web_utils_web.dart';

class UserSettingsDialog extends StatefulWidget {
  final Map<String, JsonRow> profilesMap;
  final VoidCallback onProfileUpdated;

  const UserSettingsDialog({
    super.key,
    required this.profilesMap,
    required this.onProfileUpdated,
  });

  @override
  State<UserSettingsDialog> createState() => _UserSettingsDialogState();
}

class _UserSettingsDialogState extends State<UserSettingsDialog> {
  late TextEditingController nameCtrl;
  late TextEditingController usernameCtrl;
  final transferEmailCtrl = TextEditingController();
  bool savingProfile = false;
  String? currentSessionId;
  List<JsonRow> sessions = [];
  bool loadingSessions = true;

  String? _statusMsg;
  bool _statusIsError = false;

  String get uid => supabase.auth.currentUser!.id;
  JsonRow? get myProfile => widget.profilesMap[uid];
  bool get isSuperAdmin => myProfile?['is_super_admin'] == true;

  @override
  void initState() {
    super.initState();
    nameCtrl = TextEditingController(
      text: (myProfile?['full_name'] as String?) ?? '',
    );
    usernameCtrl = TextEditingController(
      text: (myProfile?['username'] as String?) ?? '',
    );
    _loadSessions();
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    usernameCtrl.dispose();
    transferEmailCtrl.dispose();
    super.dispose();
  }

  void _showMsg(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMsg = msg;
      _statusIsError = isError;
    });
  }

  Future<void> _loadSessions() async {
    final p = await SharedPreferences.getInstance();
    currentSessionId = p.getString('current_session_row_id');
    try {
      final data = await supabase
          .from('user_sessions')
          .select()
          .eq('user_id', uid)
          .order('last_active', ascending: false);
      if (mounted) {
        setState(() {
          sessions = List<JsonRow>.from(data);
          loadingSessions = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loadingSessions = false);
    }
  }

  Future<void> _saveProfile() async {
    final newName = nameCtrl.text.trim();
    final newUsername = usernameCtrl.text.trim().toLowerCase();

    if (newName.isEmpty) {
      _showMsg(tr('نام نمایشی نمی‌تواند خالی باشد.', 'Name cannot be empty.'),
          isError: true);
      return;
    }
    if (!RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(newUsername)) {
      _showMsg(
        tr(
          'آی‌دی باید بین ۳ تا ۲۴ کاراکتر و فقط شامل حروف انگلیسی، عدد و خط زیر (_) باشد.',
          'ID must be 3-24 chars (a-z, 0-9, _).',
        ),
        isError: true,
      );
      return;
    }

    setState(() => savingProfile = true);
    try {
      final available = await supabase.rpc(
        'is_username_available',
        params: {'check_username': newUsername},
      );
      if (available != true) {
        _showMsg(
          tr(
            'این آی‌دی قبلاً توسط کاربر دیگری ثبت شده است. لطفاً آی‌دی دیگری انتخاب کنید.',
            'This ID is already taken. Please choose another one.',
          ),
          isError: true,
        );
        return;
      }

      await supabase.from('profiles').update({
        'full_name': newName,
        'username': newUsername,
      }).eq('id', uid);

      widget.onProfileUpdated();
      _showMsg(tr('نام و آی‌دی کاربری به‌روزرسانی شد.', 'Profile updated.'));
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('unique') || msg.contains('duplicate')) {
        _showMsg(
          tr('این آی‌دی تکراری است و قبلاً ثبت شده است.', 'This ID is taken.'),
          isError: true,
        );
      } else {
        _showMsg('$e', isError: true);
      }
    } finally {
      if (mounted) setState(() => savingProfile = false);
    }
  }

  Future<void> _transferSuperAdmin() async {
    final mail = transferEmailCtrl.text.trim();
    if (mail.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('انتقال مدیریت کل شرکت', 'Transfer Super Admin')),
        content: Text(
          tr(
            'آیا مطمئن هستید که مدیریت کل شرکت را به «$mail» واگذار کنید؟ پس از این کار دسترسی مدیریت کل شما بلافاصله لغو می‌شود و فقط مدیر جدید می‌تواند آن را تغییر دهد.',
            'Are you sure you want to transfer Super Admin to $mail? You will immediately lose Super Admin access.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('انصراف', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('تأیید و انتقال', 'Confirm Transfer')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase.rpc('transfer_super_admin', params: {'target_email': mail});
      widget.onProfileUpdated();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                tr('مدیریت کل با موفقیت منتقل شد.', 'Super Admin transferred.')),
          ),
        );
      }
    } catch (e) {
      _showMsg('$e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appSettings,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final screenW = MediaQuery.of(context).size.width;
        final dialogW = screenW < 540 ? screenW - 32 : 480.0;

        return AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          title: Row(
            children: [
              Icon(Icons.settings_rounded, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('تنظیمات حساب و برنامه', 'Account & App Settings'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: dialogW,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_statusMsg != null) ...[
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: _statusIsError
                            ? Colors.red.shade50
                            : Colors.green.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _statusIsError
                              ? Colors.red.shade400
                              : Colors.green.shade400,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _statusIsError
                                ? Icons.error_outline
                                : Icons.check_circle_outline,
                            size: 18,
                            color: _statusIsError
                                ? Colors.red.shade700
                                : Colors.green.shade700,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _statusMsg!,
                              style: TextStyle(
                                fontSize: 12,
                                color: _statusIsError
                                    ? Colors.red.shade900
                                    : Colors.green.shade900,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () => setState(() => _statusMsg = null),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Text(
                    tr('پروفایل کاربری', 'User Profile'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: tr('نام نمایشی', 'Display Name'),
                      prefixIcon: const Icon(Icons.person_outline, size: 20),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: usernameCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: tr('آی‌دی یکتا (برای منشن)', 'Unique ID'),
                      prefixText: '@',
                      helperText: tr(
                        'فقط حروف انگلیسی، عدد و _ (غیرتکراری)',
                        'Letters, numbers, and _ only (unique)',
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: savingProfile ? null : _saveProfile,
                      child: Text(savingProfile
                          ? tr('در حال ذخیره...', 'Saving...')
                          : tr('ذخیره نام و آی‌دی', 'Save Profile')),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.lock_reset_rounded, size: 18),
                      label: Text(
                        tr('تغییر رمز عبور (با تأیید ایمیل)',
                            'Change Password (Email Verification)'),
                      ),
                      onPressed: () async {
                        final myEmail = supabase.auth.currentUser?.email ?? '';
                        if (myEmail.isEmpty) return;
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title:
                                Text(tr('تغییر رمز عبور', 'Change Password')),
                            content: Text(
                              tr(
                                'لینک تأیید تغییر رمز عبور به ایمیل «$myEmail» ارسال شود؟ پس از کلیک روی لینک داخل ایمیل، صفحه تعیین رمز جدید برایتان باز می‌شود.',
                                'Send password change verification link to $myEmail?',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(tr('انصراف', 'Cancel')),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(tr('ارسال ایمیل تأیید', 'Send Email')),
                              ),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        try {
                          await supabase.auth.resetPasswordForEmail(
                            myEmail,
                            redirectTo:
                                'https://goudygood-145.github.io/arya-tasks/',
                          );
                          _showMsg(tr(
                            'لینک تغییر رمز به ایمیل «$myEmail» ارسال شد. لطفاً صندوق ورودی یا Spam را بررسی کنید.',
                            'Verification link sent to $myEmail.',
                          ));
                        } catch (e) {
                          _showMsg('$e', isError: true);
                        }
                      },
                    ),
                  ),
                  const Divider(height: 28),
                  Text(
                    tr('ظاهر، رنگ‌بندی و زبان', 'Appearance & Language'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(appPalettes.length, (i) {
                      final p = appPalettes[i];
                      final selected = appSettings.colorIndex == i;
                      return InkWell(
                        borderRadius: BorderRadius.circular(24),
                        onTap: () => appSettings.setColor(i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: selected
                                ? p.seed.withAlpha(35)
                                : cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: selected ? p.seed : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(radius: 8, backgroundColor: p.seed),
                              const SizedBox(width: 6),
                              Text(
                                tr(p.nameFa, p.nameEn),
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('حالت شب (تیره)', 'Dark Mode')),
                    secondary: Icon(
                      appSettings.isDark
                          ? Icons.dark_mode_rounded
                          : Icons.light_mode_rounded,
                    ),
                    value: appSettings.isDark,
                    onChanged: (v) => appSettings.setDark(v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('صدای تیک و اعلان‌ها', 'Sounds & Alerts')),
                    secondary: const Icon(Icons.volume_up_outlined),
                    value: appSettings.soundEnabled,
                    onChanged: (v) => appSettings.setSound(v),
                  ),
                  // تنظیمات اختصاصی اعلان وب (فقط روی نسخه وب نمایش داده می‌شود)
                  if (kIsWeb) ...[
                    const Divider(height: 24),
                    Text(
                      tr('تنظیمات اعلان در نسخه وب', 'Web Notification Settings'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr(
                          'نمایش اعلان‌ها روی صفحه و دسکتاپ',
                          'Show On-Screen & Desktop Alerts')),
                      subtitle: Text(
                        tr(
                          'دریافت اعلان در مرورگر و روی ویندوز حتی هنگام کار در برنامه‌های دیگر',
                          'Show alerts inside the app and on desktop even when tab is in background',
                        ),
                        style: const TextStyle(fontSize: 11),
                      ),
                      secondary: const Icon(Icons.notifications_active_outlined),
                      value: appSettings.webNotifEnabled,
                      onChanged: (v) {
                        appSettings.setWebNotifEnabled(v);
                        if (v) requestWebNotificationPermission();
                      },
                    ),
                    if (appSettings.webNotifEnabled) ...[
                      const SizedBox(height: 8),
                      Text(
                        tr('محل نمایش عمودی اعلان در صفحه:',
                            'Vertical Position:'),
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          segments: [
                            ButtonSegment(
                              value: 'top',
                              label: Text(tr('بالای صفحه', 'Top')),
                              icon: const Icon(Icons.vertical_align_top_rounded,
                                  size: 16),
                            ),
                            ButtonSegment(
                              value: 'bottom',
                              label: Text(tr('پایین صفحه', 'Bottom')),
                              icon: const Icon(
                                  Icons.vertical_align_bottom_rounded,
                                  size: 16),
                            ),
                          ],
                          selected: {appSettings.webNotifVertical},
                          onSelectionChanged: (s) =>
                              appSettings.setWebNotifVertical(s.first),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr('محل نمایش افقی اعلان در صفحه:',
                            'Horizontal Position:'),
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          segments: [
                            ButtonSegment(
                              value: 'right',
                              label: Text(tr('سمت راست', 'Right')),
                            ),
                            ButtonSegment(
                              value: 'left',
                              label: Text(tr('سمت چپ', 'Left')),
                            ),
                          ],
                          selected: {appSettings.webNotifHorizontal},
                          onSelectionChanged: (s) =>
                              appSettings.setWebNotifHorizontal(s.first),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.desktop_windows_outlined,
                              size: 18),
                          label: Text(tr(
                              'فعال‌سازی و تست اعلان دسکتاپ ویندوز',
                              'Enable & Test Desktop Notification')),
                          onPressed: () {
                            requestWebNotificationPermission();
                            showWebBrowserNotification(
                              'H.A. Tasks',
                              tr('اعلان دسکتاپ وب با موفقیت فعال شد!',
                                  'Web desktop notifications are active!'),
                            );
                            _showMsg(tr(
                              'درخواست مجوز اعلان به مرورگر ارسال شد. در صورت نمایش پیغام بالای مرورگر، روی Allow بزنید.',
                              'Notification permission requested. Click Allow if prompted.',
                            ));
                          },
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.language_rounded, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('زبان برنامه', 'Language'),
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'fa', label: Text('فارسی')),
                        ButtonSegment(value: 'en', label: Text('English')),
                      ],
                      selected: {appSettings.lang},
                      onSelectionChanged: (s) => appSettings.setLang(s.first),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(Icons.format_textdirection_r_to_l, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('جهت چیدمان صفحه', 'Page Direction'),
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                            value: true, label: Text(tr('راست‌چین', 'RTL'))),
                        ButtonSegment(
                            value: false, label: Text(tr('چپ‌چین', 'LTR'))),
                      ],
                      selected: {appSettings.isRtl},
                      onSelectionChanged: (s) => appSettings.setRtl(s.first),
                    ),
                  ),
                  const Divider(height: 28),
                  Text(
                    tr('دستگاه‌های متصل به حساب شما', 'Connected Devices'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (loadingSessions)
                    const Center(child: CircularProgressIndicator())
                  else if (sessions.isEmpty)
                    Text(
                      tr('نشستی ثبت نشده است.', 'No sessions logged.'),
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                    )
                  else
                    ...sessions.take(8).map((s) {
                      final isCurrent = s['id'] == currentSessionId;
                      final revoked = s['is_revoked'] == true;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          s['platform'] == 'Web'
                              ? Icons.computer_rounded
                              : Icons.phone_android_rounded,
                          color: revoked ? Colors.grey : cs.primary,
                        ),
                        title: Text(
                          '${s['device_name']}${isCurrent ? tr(' (این دستگاه)', ' (This device)') : ''}',
                          style: TextStyle(
                            fontSize: 13,
                            decoration:
                                revoked ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        subtitle: Text(
                          '${tr('آخرین فعالیت:', 'Last active:')} ${formatAppDate(s['last_active'] as String?, withTime: true)}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: !revoked
                            ? TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.red,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8),
                                  minimumSize: Size.zero,
                                ),
                                onPressed: () async {
                                  await supabase
                                      .from('user_sessions')
                                      .update({'is_revoked': true})
                                      .eq('id', s['id']);
                                  if (isCurrent) {
                                    await supabase.auth.signOut();
                                    if (context.mounted) Navigator.pop(context);
                                  } else {
                                    await _loadSessions();
                                  }
                                },
                                child: Text(tr('خروج', 'Logout')),
                              )
                            : Text(
                                tr('خارج شده', 'Revoked'),
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.grey),
                              ),
                      );
                    }),
                  const Divider(height: 28),
                  Text(
                    tr('ابزارها و مدیریت داده‌ها', 'Tools & Data'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.delete_outline_rounded,
                        color: Colors.orange),
                    title: Text(tr('سطل زباله (۳۰ روزه)', 'Trash Bin (30 Days)')),
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (_) =>
                            TrashBinDialog(onRestored: widget.onProfileUpdated),
                      );
                    },
                  ),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.download_for_offline_outlined,
                        color: cs.primary),
                    title: Text(tr('ورود از Microsoft To Do',
                        'Import from Microsoft To Do')),
                    onTap: () {
                      final email = supabase.auth.currentUser?.email ?? '';
                      final name =
                          (myProfile?['full_name'] as String?) ?? email;
                      showDialog(
                        context: context,
                        builder: (_) => TodoImportDialog(
                          currentUserEmail: email,
                          currentUserName: name,
                          onImported: widget.onProfileUpdated,
                        ),
                      );
                    },
                  ),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading:
                        Icon(Icons.restore_page_outlined, color: cs.primary),
                    title: Text(
                        tr('بازیابی از فایل بکاپ', 'Restore from Backup')),
                    onTap: () => showBackupRestoreDialog(
                        context, widget.onProfileUpdated),
                  ),
                  if (isSuperAdmin) ...[
                    const Divider(height: 28),
                    Row(
                      children: [
                        Icon(Icons.admin_panel_settings_rounded,
                            color: cs.error),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            tr('پنل مدیر کل شرکت', 'Company Super Admin Panel'),
                            style: TextStyle(
                                fontWeight: FontWeight.bold, color: cs.error),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr(
                        'مدیریت وضعیت و تغییر مستقیم رمز کارمندان (آیکون کلید نارنجی برای تعیین رمز جدید بدون نیاز به ایمیل):',
                        'Manage employees & set passwords directly (orange key icon):',
                      ),
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    ...widget.profilesMap.values.map((p) {
                      final active = p['is_active'] != false;
                      final isMe = p['id'] == uid;
                      final uname = (p['username'] ?? '').toString();
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${p['full_name'] ?? 'کاربر'}${uname.isNotEmpty ? ' (@$uname)' : ''}',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          (p['email'] ?? '').toString(),
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: isMe
                            ? Chip(label: Text(tr('مدیر کل', 'Super Admin')))
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: tr('تغییر مستقیم رمز عبور',
                                        'Set Password Directly'),
                                    icon: const Icon(Icons.key_rounded,
                                        size: 20, color: Colors.orange),
                                    onPressed: () async {
                                      final passCtrl = TextEditingController();
                                      final newPass = await showDialog<String>(
                                        context: context,
                                        builder: (ctx) => AlertDialog(
                                          title: Text(tr('تعیین رمز جدید',
                                              'Set New Password')),
                                          content: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${p['full_name'] ?? ''} (${p['email'] ?? ''})',
                                                style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.bold),
                                              ),
                                              const SizedBox(height: 12),
                                              TextField(
                                                controller: passCtrl,
                                                autofocus: true,
                                                textDirection:
                                                    TextDirection.ltr,
                                                decoration: InputDecoration(
                                                  labelText: tr(
                                                      'رمز عبور جدید (حداقل ۶ کاراکتر)',
                                                      'New password (6+ chars)'),
                                                  border:
                                                      const OutlineInputBorder(),
                                                  isDense: true,
                                                ),
                                              ),
                                            ],
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx),
                                              child: Text(
                                                  tr('انصراف', 'Cancel')),
                                            ),
                                            FilledButton(
                                              onPressed: () => Navigator.pop(
                                                  ctx, passCtrl.text.trim()),
                                              child: Text(
                                                  tr('ذخیره رمز', 'Save')),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (newPass == null ||
                                          newPass.length < 6) {
                                        if (newPass != null) {
                                          _showMsg(
                                            tr('رمز عبور باید حداقل ۶ کاراکتر باشد.',
                                                'Password must be 6+ chars.'),
                                            isError: true,
                                          );
                                        }
                                        return;
                                      }
                                      try {
                                        await supabase.rpc(
                                          'admin_set_user_password',
                                          params: {
                                            'target_user_id': p['id'],
                                            'new_password': newPass,
                                          },
                                        );
                                        _showMsg(tr(
                                          'رمز عبور «${p['full_name']}» تغییر کرد و حسابش فعال شد.',
                                          'Password updated and account confirmed.',
                                        ));
                                      } catch (e) {
                                        _showMsg('$e', isError: true);
                                      }
                                    },
                                  ),
                                  Switch(
                                    value: active,
                                    onChanged: (val) async {
                                      await supabase.rpc(
                                        'set_user_active_status',
                                        params: {
                                          'target_user_id': p['id'],
                                          'active_state': val,
                                        },
                                      );
                                      widget.onProfileUpdated();
                                      if (mounted) setState(() {});
                                    },
                                  ),
                                ],
                              ),
                      );
                    }),
                    const SizedBox(height: 10),
                    TextField(
                      controller: transferEmailCtrl,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        hintText: tr(
                            'ایمیل مدیر جدید شرکت برای انتقال',
                            'New Super Admin email'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: Colors.red),
                        onPressed: _transferSuperAdmin,
                        child: Text(tr('انتقال مدیریت کل', 'Transfer')),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () async {
                await supabase.auth.signOut();
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: Text(tr('خروج از حساب', 'Sign Out')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('بستن', 'Close')),
            ),
          ],
        );
      },
    );
  }
}

// سطل زباله اختصاصی (۳۰ روز قابل بازیابی در نرم‌افزار)
class TrashBinDialog extends StatefulWidget {
  final VoidCallback onRestored;
  const TrashBinDialog({super.key, required this.onRestored});

  @override
  State<TrashBinDialog> createState() => _TrashBinDialogState();
}

class _TrashBinDialogState extends State<TrashBinDialog> {
  List<JsonRow> deletedTasks = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _loadTrash();
  }

  Future<void> _loadTrash() async {
    setState(() => loading = true);
    try {
      final cutoff = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: trashVisibleDays))
          .toIso8601String();
      final data = await supabase
          .from('tasks')
          .select('id, title, deleted_at, lists(title)')
          .not('deleted_at', 'is', null)
          .gte('deleted_at', cutoff)
          .order('deleted_at', ascending: false);
      if (mounted) {
        setState(() {
          deletedTasks = List<JsonRow>.from(data);
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      title: Row(
        children: [
          const Icon(Icons.delete_outline_rounded, color: Colors.orange),
          const SizedBox(width: 8),
          Expanded(child: Text(tr('سطل زباله (۳۰ روزه)', 'Trash Bin (30 Days)'))),
        ],
      ),
      content: SizedBox(
        width: 450,
        child: loading
            ? const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              )
            : deletedTasks.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      tr(
                        'سطل زباله خالی است. کارهای حذف‌شده تا ۳۰ روز اینجا قابل بازیابی هستند.',
                        'Trash bin is empty. Deleted tasks stay here for 30 days.',
                      ),
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: deletedTasks.length,
                      itemBuilder: (_, i) {
                        final t = deletedTasks[i];
                        final delDt = DateTime.tryParse(
                                (t['deleted_at'] as String?) ?? '') ??
                            DateTime.now();
                        final daysLeft = (trashVisibleDays -
                                DateTime.now().difference(delDt).inDays)
                            .clamp(1, trashVisibleDays);
                        final listTitle =
                            (t['lists'] as JsonRow?)?['title'] ?? '';
                        return ListTile(
                          dense: true,
                          title: Text(t['title'] as String),
                          subtitle: Text(
                            '$listTitle • ${toPersianDigits(daysLeft.toString())} ${tr('روز تا حذف خودکار', 'days left')}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: () async {
                              await supabase.from('tasks').update({
                                'deleted_at': null,
                                'deleted_by': null,
                              }).eq('id', t['id']);
                              widget.onRestored();
                              await _loadTrash();
                            },
                            child: Text(tr('بازیابی', 'Restore')),
                          ),
                        );
                      },
                    ),
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('بستن', 'Close')),
        ),
      ],
    );
  }
}

// ابزار ورود اطلاعات از Microsoft To Do (نامحدود، ثبت دسته‌ای سریع، سازگار با ویندوز و موبایل)
class TodoImportDialog extends StatefulWidget {
  final String currentUserEmail;
  final String currentUserName;
  final VoidCallback onImported;

  const TodoImportDialog({
    super.key,
    required this.currentUserEmail,
    required this.currentUserName,
    required this.onImported,
  });

  @override
  State<TodoImportDialog> createState() => _TodoImportDialogState();
}

class _TodoImportDialogState extends State<TodoImportDialog> {
  Map<String, List<JsonRow>> parsedLists = {};
  Set<String> selectedLists = {};
  String importMode = 'unchecked';
  bool importing = false;
  int importedCount = 0;
  int totalToImport = 0;
  String? errorMsg;

  String? _normalizeDueDate(dynamic raw) {
    String? str;
    if (raw is Map && raw['dateTime'] != null) {
      str = raw['dateTime'].toString();
    } else if (raw is String && raw.trim().isNotEmpty) {
      str = raw.trim();
    }
    if (str == null) return null;
    final dt = DateTime.tryParse(str);
    if (dt == null) return null;
    return DateTime.utc(dt.year, dt.month, dt.day, 12).toIso8601String();
  }

  String _normalizeRecurrence(dynamic raw) {
    if (raw is String) {
      final v = raw.toLowerCase();
      if (v == 'daily' || v == 'weekly' || v == 'monthly') return v;
      return 'none';
    }
    if (raw is Map) {
      final pType =
          (raw['pattern'] is Map ? raw['pattern']['type'] : raw['type'])
                  ?.toString()
                  .toLowerCase() ??
              '';
      if (pType.contains('daily')) return 'daily';
      if (pType.contains('weekly')) return 'weekly';
      if (pType.contains('monthly')) return 'monthly';
    }
    return 'none';
  }

  List<JsonRow> _extractSubtasks(dynamic raw) {
    final result = <JsonRow>[];
    if (raw is! List) return result;
    for (final item in raw) {
      if (item is Map) {
        final title =
            (item['displayName'] ?? item['title'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final done = item['isChecked'] == true || item['is_completed'] == true;
        result.add({'title': title, 'is_completed': done});
      }
    }
    return result;
  }

  List<String> _parseCsvLine(String line) {
    final cols = <String>[];
    final sb = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          sb.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        cols.add(sb.toString().trim());
        sb.clear();
      } else {
        sb.write(ch);
      }
    }
    cols.add(sb.toString().trim());
    return cols;
  }

  JsonRow _parseTaskMap(Map t) {
    final isImportant = t['importance']?.toString().toLowerCase() == 'high' ||
        t['is_starred'] == true;
    final rawPriority = t['priority']?.toString().toLowerCase();
    final priority = isImportant
        ? 'urgent'
        : (rawPriority == 'urgent' || rawPriority == 'medium'
            ? rawPriority!
            : 'normal');
    final rawTags = (t['categories'] is List)
        ? t['categories'] as List
        : ((t['tags'] is List) ? t['tags'] as List : []);
    final tags = rawTags
        .map((e) => e.toString().trim().replaceAll('#', ''))
        .where((e) => e.isNotEmpty)
        .toList();

    return {
      'title': (t['title'] ?? t['subject'] ?? '').toString().trim(),
      'is_completed':
          t['status']?.toString().toLowerCase() == 'completed' ||
              t['is_completed'] == true,
      'notes': (t['body'] is Map ? t['body']['content'] : t['notes'])
              ?.toString()
              .trim() ??
          '',
      'due_date': _normalizeDueDate(t['dueDateTime'] ?? t['due_date']),
      'is_starred': isImportant,
      'priority': priority,
      'tags': tags,
      'recurrence': _normalizeRecurrence(t['recurrence']),
      'subtasks': _extractSubtasks(t['checklistItems'] ?? t['subtasks']),
    };
  }

  Future<void> _pickFile() async {
    setState(() => errorMsg = null);
    final file = await openFile();
    if (file == null) return;
    try {
      final bytes = await file.readAsBytes();
      var content = utf8.decode(bytes, allowMalformed: true);
      if (content.startsWith('\uFEFF')) {
        content = content.substring(1);
      }
      content = content.trim();
      final Map<String, List<JsonRow>> grouped = {};

      if (content.startsWith('{') || content.startsWith('[')) {
        final decoded = jsonDecode(content);
        List rawLists = [];
        if (decoded is Map) {
          if (decoded['lists'] is List) {
            rawLists = decoded['lists'] as List;
          } else if (decoded['value'] is List) {
            rawLists = decoded['value'] as List;
          } else if (decoded['tasks'] is List) {
            rawLists = [
              {'displayName': 'لیست To Do', 'tasks': decoded['tasks']}
            ];
          }
        } else if (decoded is List) {
          rawLists = decoded;
        }

        for (final item in rawLists) {
          if (item is Map) {
            if (item['tasks'] is List) {
              final lName =
                  (item['displayName'] ?? item['title'] ?? 'لیست To Do')
                      .toString()
                      .trim();
              final tasks = item['tasks'] as List;
              grouped.putIfAbsent(lName.isEmpty ? 'لیست To Do' : lName, () => []);
              for (final t in tasks) {
                if (t is Map) {
                  final parsed = _parseTaskMap(t);
                  if ((parsed['title'] as String).isNotEmpty) {
                    grouped[lName.isEmpty ? 'لیست To Do' : lName]!.add(parsed);
                  }
                }
              }
            } else if (item['title'] != null || item['subject'] != null) {
              final parsed = _parseTaskMap(item);
              if ((parsed['title'] as String).isNotEmpty) {
                grouped.putIfAbsent('لیست To Do', () => []).add(parsed);
              }
            }
          }
        }
      } else {
        final lines = const LineSplitter().convert(content);
        for (int i = 1; i < lines.length; i++) {
          if (lines[i].trim().isEmpty) continue;
          final cols = _parseCsvLine(lines[i]);
          if (cols.length < 2) continue;
          final lName = cols[0].isEmpty ? 'To Do' : cols[0];
          final tTitle = cols[1];
          if (tTitle.isEmpty) continue;
          final done = cols.length > 2 &&
              ['true', '1', 'completed', 'yes', 'done']
                  .contains(cols[2].toLowerCase());
          final notes = cols.length > 3 ? cols[3] : '';
          final due = cols.length > 4 ? _normalizeDueDate(cols[4]) : null;
          grouped.putIfAbsent(lName, () => []).add({
            'title': tTitle,
            'is_completed': done,
            'notes': notes,
            'due_date': due,
            'is_starred': false,
            'priority': 'normal',
            'tags': <String>[],
            'recurrence': 'none',
            'subtasks': <JsonRow>[],
          });
        }
      }

      if (grouped.isEmpty) {
        setState(() {
          errorMsg = tr(
            'لیستی در فایل انتخاب‌شده شناسایی نشد. مطمئن شوید فایل خروجی JSON (از Graph Explorer) یا CSV معتبر است.',
            'No lists found in the selected JSON/CSV file.',
          );
        });
        return;
      }

      setState(() {
        parsedLists = grouped;
        selectedLists = grouped.keys.toSet();
      });
    } catch (e) {
      setState(() => errorMsg = '${tr('خطا در خواندن فایل:', 'Parse error:')} $e');
    }
  }

  Future<void> _doImport() async {
    if (selectedLists.isEmpty) return;

    int total = 0;
    for (final listName in selectedLists) {
      for (final t in (parsedLists[listName] ?? [])) {
        final done = t['is_completed'] == true;
        if (importMode == 'unchecked' && done) continue;
        if (importMode == 'checked' && !done) continue;
        if ((t['title'] ?? '').toString().isNotEmpty) total++;
      }
    }

    setState(() {
      importing = true;
      importedCount = 0;
      totalToImport = total;
      errorMsg = null;
    });

    try {
      final uid = supabase.auth.currentUser!.id;
      const chunkSize = 80;

      for (final listName in selectedLists) {
        final created = await supabase
            .from('lists')
            .insert({
              'title': listName,
              'owner_id': uid,
              'created_by_name': widget.currentUserName,
            })
            .select('id')
            .single();
        final newListId = created['id'] as String;

        final validTasks = (parsedLists[listName] ?? []).where((t) {
          final title = (t['title'] ?? '').toString();
          if (title.isEmpty) return false;
          final done = t['is_completed'] == true;
          if (importMode == 'unchecked' && done) return false;
          if (importMode == 'checked' && !done) return false;
          return true;
        }).toList();

        for (int i = 0; i < validTasks.length; i += chunkSize) {
          final end = (i + chunkSize > validTasks.length)
              ? validTasks.length
              : i + chunkSize;
          final batch = validTasks.sublist(i, end);

          final taskPayloads = batch.map((t) {
            return {
              'list_id': newListId,
              'title': t['title'],
              'notes': (t['notes'] ?? '').toString(),
              'is_completed': t['is_completed'] == true,
              'due_date': t['due_date'],
              'is_starred': t['is_starred'] == true,
              'priority': t['priority'] ?? 'normal',
              'tags': t['tags'] ?? [],
              'recurrence': t['recurrence'] ?? 'none',
              'created_by': uid,
              'created_by_name': widget.currentUserName,
            };
          }).toList();

          final insertedTasks = await supabase
              .from('tasks')
              .insert(taskPayloads)
              .select('id');

          final notePayloads = [];
          final subPayloads = [];

          for (int j = 0; j < insertedTasks.length && j < batch.length; j++) {
            final newTaskId = insertedTasks[j]['id'] as String;
            final orig = batch[j];
            final notes = (orig['notes'] ?? '').toString();
            if (notes.isNotEmpty) {
              notePayloads.add({
                'task_id': newTaskId,
                'content': notes,
                'author_id': uid,
                'author_name': widget.currentUserName,
                'action': 'created',
              });
            }
            final subs = (orig['subtasks'] as List?) ?? [];
            for (final s in subs) {
              if (s is Map && (s['title'] ?? '').toString().isNotEmpty) {
                subPayloads.add({
                  'task_id': newTaskId,
                  'title': s['title'],
                  'is_completed': s['is_completed'] == true,
                });
              }
            }
          }

          if (notePayloads.isNotEmpty) {
            await supabase.from('note_history').insert(notePayloads);
          }
          if (subPayloads.isNotEmpty) {
            for (int k = 0; k < subPayloads.length; k += 150) {
              final sEnd = (k + 150 > subPayloads.length)
                  ? subPayloads.length
                  : k + 150;
              await supabase
                  .from('subtasks')
                  .insert(subPayloads.sublist(k, sEnd));
            }
          }

          if (mounted) {
            setState(() => importedCount += batch.length);
          }
        }
      }

      widget.onImported();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(
              '${toPersianDigits(importedCount.toString())} کار با تمام جزئیات وارد شد.',
              'Imported $importedCount tasks successfully.',
            )),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          importing = false;
          errorMsg = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      title: Text(tr('ورود اطلاعات از Microsoft To Do', 'Import from Microsoft To Do')),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilledButton.tonalIcon(
                onPressed: importing ? null : _pickFile,
                icon: const Icon(Icons.upload_file_rounded),
                label: Text(tr('انتخاب فایل خروجی To Do (JSON یا CSV)', 'Select To Do JSON/CSV file')),
              ),
              if (importing) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: totalToImport > 0 ? importedCount / totalToImport : null,
                ),
                const SizedBox(height: 6),
                Text(
                  tr(
                    'در حال انتقال: ${toPersianDigits(importedCount.toString())} از ${toPersianDigits(totalToImport.toString())} کار...',
                    'Importing $importedCount of $totalToImport tasks...',
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(errorMsg!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
              if (parsedLists.isNotEmpty && !importing) ...[
                const Divider(height: 24),
                Text(
                  tr('کدام لیست‌ها وارد شوند؟', 'Which lists to import?'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                ...parsedLists.entries.map((e) => CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${e.key} (${toPersianDigits(e.value.length.toString())})'),
                      value: selectedLists.contains(e.key),
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            selectedLists.add(e.key);
                          } else {
                            selectedLists.remove(e.key);
                          }
                        });
                      },
                    )),
                const SizedBox(height: 8),
                Text(
                  tr('وضعیت کارها:', 'Which tasks to include?'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('فقط کارهای تیک‌نخورده', 'Unchecked only')),
                  value: 'unchecked',
                  groupValue: importMode,
                  onChanged: (v) => setState(() => importMode = v!),
                ),
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('فقط کارهای تیک‌خورده', 'Completed only')),
                  value: 'checked',
                  groupValue: importMode,
                  onChanged: (v) => setState(() => importMode = v!),
                ),
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('هر دو (تیک‌خورده و تیک‌نخورده)', 'Both')),
                  value: 'both',
                  groupValue: importMode,
                  onChanged: (v) => setState(() => importMode = v!),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: importing ? null : () => Navigator.pop(context),
          child: Text(tr('انصراف', 'Cancel')),
        ),
        if (parsedLists.isNotEmpty)
          FilledButton(
            onPressed: importing ? null : _doImport,
            child: Text(importing ? tr('در حال ورود...', 'Importing...') : tr('شروع ورود', 'Import')),
          ),
      ],
    );
  }
}

// ابزار بازیابی از فایل بکاپ ماهانه
Future<void> showBackupRestoreDialog(
  BuildContext context,
  VoidCallback onRestored,
) async {
  final file = await openFile();
  if (file == null || !context.mounted) return;
  try {
    final decoded = jsonDecode(utf8.decode(await file.readAsBytes()));
    if (decoded is! Map) throw 'فرمت فایل بکاپ معتبر نیست.';
    final lists = (decoded['lists'] as List?) ?? [];
    final tasks = (decoded['tasks'] as List?) ?? [];
    final subtasks = (decoded['subtasks'] as List?) ?? [];

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('بازیابی از فایل بکاپ', 'Restore from Backup')),
        content: Text(
          tr(
            'فایل شامل ${toPersianDigits(lists.length.toString())} لیست و ${toPersianDigits(tasks.length.toString())} کار است. موارد پاک‌شده بدون آسیب به اطلاعات فعلی بازیابی شوند؟',
            'Backup has ${lists.length} lists and ${tasks.length} tasks. Restore missing items?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('بازیابی', 'Restore')),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    for (final l in lists) {
      await supabase.from('lists').upsert(Map<String, dynamic>.from(l));
    }
    for (int i = 0; i < tasks.length; i += 100) {
      final end = (i + 100 > tasks.length) ? tasks.length : i + 100;
      final chunk = tasks.sublist(i, end).map((t) {
        final row = Map<String, dynamic>.from(t);
        row['deleted_at'] = null;
        return row;
      }).toList();
      await supabase.from('tasks').upsert(chunk);
    }
    for (int i = 0; i < subtasks.length; i += 150) {
      final end = (i + 150 > subtasks.length) ? subtasks.length : i + 150;
      final chunk = subtasks
          .sublist(i, end)
          .map((s) => Map<String, dynamic>.from(s))
          .toList();
      await supabase.from('subtasks').upsert(chunk);
    }
    onRestored();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('بازیابی با موفقیت انجام شد.', 'Restore successful.'))),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${tr('خطا در بازیابی:', 'Restore error:')} $e')),
      );
    }
  }
}

// خروجی گزارش CSV از لیست برای اکسل و جلسات
String _csvEscape(String value) {
  final clean = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  return '"${clean.replaceAll('"', '""')}"';
}

// خروجی اکسل استاندارد (UTF-8 BOM) با دانلود مستقیم فایل و پشتیبانی کامل از فارسی
Future<void> exportTasksCsvToClipboard(
  BuildContext context,
  String listTitle,
  List<JsonRow> tasks,
  Map<String, JsonRow> profilesMap,
) async {
  final taskIds = tasks.map((t) => t['id'] as String).toList();
  final Map<String, List<JsonRow>> subsByTask = {};
  try {
    if (taskIds.isNotEmpty) {
      final subRows = await supabase
          .from('subtasks')
          .select('task_id, title, is_completed')
          .inFilter('task_id', taskIds)
          .order('sort_order', ascending: true);
      for (final s in (subRows as List)) {
        final tid = s['task_id'] as String;
        subsByTask.putIfAbsent(tid, () => []).add(JsonRow.from(s));
      }
    }
  } catch (_) {}

  final sb = StringBuffer();
  sb.writeln([
    tr('ردیف', 'No.'),
    tr('عنوان کار', 'Title'),
    tr('وضعیت', 'Status'),
    tr('اولویت', 'Priority'),
    tr('ستاره‌دار', 'Starred'),
    tr('مسئول', 'Assignee'),
    tr('تاریخ سررسید', 'Due Date'),
    tr('پیشرفت زیروظایف', 'Subtasks Progress'),
    tr('زیروظایف', 'Subtasks'),
    tr('برچسب‌ها', 'Tags'),
    tr('توضیحات و یادداشت', 'Notes'),
    tr('ایجادکننده', 'Created By'),
    tr('تاریخ ایجاد', 'Created At'),
    tr('تاریخ انجام', 'Completed At'),
  ].map(_csvEscape).join(','));

  for (int i = 0; i < tasks.length; i++) {
    final t = tasks[i];
    final tid = t['id'] as String;
    final isDone = t['is_completed'] == true;
    final prioRaw = (t['priority'] ?? 'normal').toString();
    final prioFa = prioRaw == 'urgent'
        ? tr('فوری', 'Urgent')
        : (prioRaw == 'medium' ? tr('متوسط', 'Medium') : tr('عادی', 'Normal'));
    final assigneeId = t['assigned_to'] as String?;
    final assigneeName = assigneeId != null
        ? (profilesMap[assigneeId]?['full_name'] ??
                profilesMap[assigneeId]?['email'] ??
                '')
            .toString()
        : '';
    final subs = subsByTask[tid] ?? [];
    final doneSubs = subs.where((s) => s['is_completed'] == true).length;
    final isFa = appSettings.language == 'fa';
    final rowNum = isFa ? toPersianDigits((i + 1).toString()) : '${i + 1}';
    final subProgress = subs.isEmpty
        ? ''
        : (isFa
            ? '${toPersianDigits(doneSubs.toString())} از ${toPersianDigits(subs.length.toString())}'
            : '$doneSubs of ${subs.length}');
    final subText = subs
        .map((s) => '${s['is_completed'] == true ? '✓' : '○'} ${s['title']}')
        .join(' | ');
    final tags =
        ((t['tags'] as List?) ?? []).map((e) => '#$e').join(' ');

    sb.writeln([
      rowNum,
      (t['title'] ?? '').toString(),
      isDone ? tr('انجام‌شده', 'Completed') : tr('باز', 'Open'),
      prioFa,
      t['is_starred'] == true ? tr('بله', 'Yes') : tr('خیر', 'No'),
      assigneeName,
      formatAppDate(t['due_date'] as String?),
      subProgress,
      subText,
      tags,
      (t['notes'] ?? '').toString(),
      (t['created_by_name'] ?? '').toString(),
      formatAppDate(t['created_at'] as String?, withTime: true),
      isDone ? formatAppDate(t['completed_at'] as String?, withTime: true) : '',
    ].map(_csvEscape).join(','));
  }

  final fileName = 'HA-Tasks-$listTitle.csv';
  final saved = await exportCsvFile(fileName, sb.toString());
  if (!saved) {
    await Clipboard.setData(ClipboardData(text: sb.toString()));
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? tr('فایل اکسل «$fileName» با موفقیت آماده و دانلود شد.',
                  'Excel CSV "$fileName" exported successfully.')
              : tr('گزارش در حافظه کپی شد.', 'Report copied to clipboard.'),
        ),
      ),
    );
  }
}
