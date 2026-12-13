import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core.dart';
import 'settings_and_tools.dart';
import 'task_detail.dart';
import 'updater_stub.dart' if (dart.library.io) 'updater_android.dart';
import 'fcm_stub.dart' if (dart.library.io) 'fcm_android.dart';
import 'web_utils_stub.dart' if (dart.library.js_interop) 'web_utils_web.dart';

class _ListDragData {
  final JsonRow list;
  const _ListDragData(this.list);
}

class _TaskDragData {
  final JsonRow task;
  const _TaskDragData(this.task);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    await BrowserContextMenu.disableContextMenu();
  }
  await appSettings.load();
  syncWebDocumentDirection(appSettings.isRtl, appSettings.lang);
  await Supabase.initialize(
    url: supabaseUrl,
    anonKey: supabaseAnonKey,
  );
  runApp(const AryaTasksApp());
}

class AryaTasksApp extends StatelessWidget {
  const AryaTasksApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appSettings,
      builder: (context, _) {
        syncWebDocumentDirection(appSettings.isRtl, appSettings.lang);
        return MaterialApp(
          title: 'H.A. Tasks',
          debugShowCheckedModeBanner: false,
          theme: appSettings.buildTheme(Brightness.light),
          darkTheme: appSettings.buildTheme(Brightness.dark),
          themeMode: appSettings.isDark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) {
            return Directionality(
              textDirection:
                  appSettings.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const AuthGate(),
        );
      },
    );
  }
}

const String appWebRedirectUrl = 'https://goudygood-145.github.io/arya-tasks/';

bool isStrongAppPassword(String pass) {
  if (pass.length < 8) return false;
  final hasUpper = RegExp(r'[A-Z]').hasMatch(pass);
  final hasLower = RegExp(r'[a-z]').hasMatch(pass);
  final hasDigit = RegExp(r'[0-9]').hasMatch(pass);
  final hasSymbol =
      RegExp(r'''[!@#$%^&*(),.?":{}|<>_\-+=\[\]\\\/~`;']''').hasMatch(pass);
  return hasUpper && hasLower && hasDigit && hasSymbol;
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _isRecoveryMode = false;
  Session? _session;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _session = supabase.auth.currentSession;
    _authSub = supabase.auth.onAuthStateChange.listen((data) {
      if (!mounted) return;
      setState(() {
        _session = data.session;
        if (data.event == AuthChangeEvent.passwordRecovery) {
          _isRecoveryMode = true;
        } else if (data.event == AuthChangeEvent.signedOut) {
          _isRecoveryMode = false;
        }
      });
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isRecoveryMode && _session != null) {
      return ResetPasswordScreen(
        onDone: () {
          if (mounted) setState(() => _isRecoveryMode = false);
        },
      );
    }
    if (_session != null) {
      return const HomeScreen();
    }
    return const AuthScreen();
  }
}

class ResetPasswordScreen extends StatefulWidget {
  final VoidCallback onDone;
  const ResetPasswordScreen({super.key, required this.onDone});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final newPassCtrl = TextEditingController();
  final confirmPassCtrl = TextEditingController();
  bool obscure = true;
  bool saving = false;

  @override
  void dispose() {
    newPassCtrl.dispose();
    confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveNewPassword() async {
    final p1 = newPassCtrl.text.trim();
    final p2 = confirmPassCtrl.text.trim();

    if (!isStrongAppPassword(p1)) {
      _showMsg(tr(
        'رمز عبور باید حداقل ۸ کاراکتر و شامل حروف بزرگ و کوچک انگلیسی، عدد و علامت (مثل @#\$) باشد.',
        'Password must be 8+ chars with uppercase, lowercase, number, and symbol.',
      ));
      return;
    }
    if (p1 != p2) {
      _showMsg(tr('رمز عبور جدید و تکرار آن یکسان نیستند.',
          'Passwords do not match.'));
      return;
    }

    setState(() => saving = true);
    try {
      await supabase.auth.updateUser(UserAttributes(password: p1));
      _showMsg(tr('رمز عبور شما با موفقیت تغییر کرد.',
          'Password updated successfully.'));
      widget.onDone();
    } on AuthException catch (e) {
      _showMsg('${tr('خطا:', 'Error:')} ${e.message}');
    } catch (e) {
      _showMsg('$e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surfaceContainerLow,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_reset_rounded, size: 56, color: cs.primary),
                    const SizedBox(height: 12),
                    Text(
                      tr('تعیین رمز عبور جدید', 'Set New Password'),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'لطفاً رمز عبور جدید حساب خود را وارد کنید.',
                        'Please enter your new password.',
                      ),
                      style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: newPassCtrl,
                      obscureText: obscure,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: tr('رمز عبور جدید', 'New Password'),
                        helperText: tr(
                          'حداقل ۸ کاراکتر شامل حروف بزرگ و کوچک انگلیسی، عدد و علامت (مثل @#\$)',
                          'Min 8 chars: uppercase, lowercase, number & symbol (@#\$)',
                        ),
                        helperMaxLines: 2,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => obscure = !obscure),
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: confirmPassCtrl,
                      obscureText: obscure,
                      textDirection: TextDirection.ltr,
                      onSubmitted: (_) => _saveNewPassword(),
                      decoration: InputDecoration(
                        labelText:
                            tr('تکرار رمز عبور جدید', 'Confirm New Password'),
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: saving ? null : _saveNewPassword,
                        child: saving
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Text(tr('ذخیره رمز جدید و ورود', 'Save Password')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool isLogin = true;
  bool loading = false;
  bool obscurePass = true;
  final emailCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final usernameCtrl = TextEditingController();

  @override
  void dispose() {
    emailCtrl.dispose();
    passCtrl.dispose();
    nameCtrl.dispose();
    usernameCtrl.dispose();
    super.dispose();
  }

  Future<void> _forgotPasswordDialog() async {
    final resetEmailCtrl = TextEditingController(text: emailCtrl.text.trim());
    bool sending = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('بازیابی رمز عبور', 'Reset Password')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'ایمیل حساب خود را وارد کنید تا لینک تغییر رمز عبور برایتان ارسال شود.',
                  'Enter your email to receive a password reset link.',
                ),
                style: const TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: resetEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: tr('ایمیل', 'Email'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(ctx),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      final mail = resetEmailCtrl.text.trim();
                      if (mail.isEmpty || !mail.contains('@')) {
                        _showMsg(tr('لطفاً ایمیل معتبر وارد کنید.',
                            'Enter a valid email.'));
                        return;
                      }
                      setD(() => sending = true);
                      try {
                        await supabase.auth.resetPasswordForEmail(
                          mail,
                          redirectTo: appWebRedirectUrl,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        _showMsg(tr(
                          'لینک تغییر رمز به ایمیل «$mail» ارسال شد. روی لینک داخل ایمیل بزنید تا صفحه تعیین رمز جدید باز شود.',
                          'Password reset link sent to $mail.',
                        ));
                      } on AuthException catch (e) {
                        setD(() => sending = false);
                        _showMsg('${tr('خطا:', 'Error:')} ${e.message}');
                      } catch (e) {
                        setD(() => sending = false);
                        _showMsg('$e');
                      }
                    },
              child: Text(sending
                  ? tr('در حال ارسال...', 'Sending...')
                  : tr('ارسال لینک بازیابی', 'Send Link')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final email = emailCtrl.text.trim();
    final pass = passCtrl.text.trim();
    final name = nameCtrl.text.trim();
    final username = usernameCtrl.text.trim().toLowerCase();

    if (email.isEmpty || !email.contains('@')) {
      _showMsg(tr('لطفاً یک ایمیل معتبر وارد کنید.', 'Enter a valid email.'));
      return;
    }
    if (isLogin) {
      if (pass.length < 6) {
        _showMsg(tr('رمز عبور را وارد کنید.', 'Enter your password.'));
        return;
      }
    } else {
      if (name.isEmpty) {
        _showMsg(tr('نام و نام خانوادگی را وارد کنید.', 'Enter your full name.'));
        return;
      }
      if (!RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(username)) {
        _showMsg(tr(
          'آی‌دی یکتا باید بین ۳ تا ۲۴ کاراکتر و فقط شامل حروف انگلیسی، عدد و خط زیر (_) باشد.',
          'Unique ID must be 3-24 chars (a-z, 0-9, _).',
        ));
        return;
      }
      if (!isStrongAppPassword(pass)) {
        _showMsg(tr(
          'رمز عبور ضعیف است! باید حداقل ۸ کاراکتر و شامل حروف بزرگ، حروف کوچک انگلیسی، عدد و علامت (مثل @#\$) باشد.',
          'Password must be 8+ chars with uppercase, lowercase, number, and symbol.',
        ));
        return;
      }
    }

    setState(() => loading = true);
    try {
      if (isLogin) {
        final res = await supabase.auth
            .signInWithPassword(email: email, password: pass);
        final uid = res.user?.id;
        if (uid != null) {
          final prof = await supabase
              .from('profiles')
              .select('is_active')
              .eq('id', uid)
              .maybeSingle();
          if (prof != null && prof['is_active'] == false) {
            await supabase.auth.signOut();
            _showMsg(tr('حساب کاربری شما توسط مدیر کل غیرفعال شده است.',
                'Your account has been deactivated by admin.'));
            return;
          }
        }
        TextInput.finishAutofillContext();
      } else {
        final available = await supabase.rpc(
          'is_username_available',
          params: {'check_username': username},
        );
        if (available != true) {
          _showMsg(tr(
            'این آی‌دی قبلاً توسط کاربر دیگری انتخاب شده است. لطفاً آی‌دی دیگری وارد کنید.',
            'This ID is already taken. Please choose another one.',
          ));
          return;
        }

        final res = await supabase.auth.signUp(
          email: email,
          password: pass,
          data: {'full_name': name, 'username': username},
        );
        TextInput.finishAutofillContext();
        if (res.session == null && mounted) {
          await showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(
                  tr('تأیید ایمیل الزامی است', 'Email Confirmation Required')),
              content: Text(
                tr(
                  'لینک تأیید به ایمیل «$email» ارسال شد. لطفاً صندوق ورودی (یا پوشه Spam) ایمیل خود را باز کرده و روی لینک تأیید کلیک کنید، سپس وارد شوید.',
                  'A verification link was sent to $email. Please confirm your email before signing in.',
                ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr('متوجه شدم', 'OK')),
                ),
              ],
            ),
          );
          setState(() => isLogin = true);
        }
      }
    } on AuthException catch (e) {
      _showMsg('${tr('خطا:', 'Error:')} ${e.message}');
    } catch (e) {
      _showMsg('${tr('خطای ارتباط با سرور:', 'Connection error:')} $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surfaceContainerLow,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: AutofillGroup(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const HaLogoBadge(size: 64),
                      const SizedBox(height: 14),
                      Text(
                        isLogin
                            ? tr('ورود به میز کار H.A.', 'Sign in to H.A. Tasks')
                            : tr('ثبت‌نام همکار جدید', 'Create Employee Account'),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 22),
                      if (!isLogin) ...[
                        TextField(
                          controller: nameCtrl,
                          autofillHints: const [AutofillHints.name],
                          decoration: InputDecoration(
                            labelText: tr('نام و نام خانوادگی', 'Full Name'),
                            prefixIcon: const Icon(Icons.person_outline),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: usernameCtrl,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(
                            labelText:
                                tr('آی‌دی یکتا (مثلاً ali_rezaei)', 'Unique ID'),
                            prefixIcon:
                                const Icon(Icons.alternate_email_rounded),
                            helperText: tr(
                              'حروف انگلیسی، عدد و _ (غیرتکراری برای منشن کردن)',
                              'Letters, numbers & _ only (unique)',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [
                          AutofillHints.email,
                          AutofillHints.username,
                        ],
                        decoration: InputDecoration(
                          labelText: tr('ایمیل سازمانی یا شخصی', 'Email'),
                          prefixIcon: const Icon(Icons.email_outlined),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: passCtrl,
                        obscureText: obscurePass,
                        textDirection: TextDirection.ltr,
                        autofillHints: isLogin
                            ? const [AutofillHints.password]
                            : const [AutofillHints.newPassword],
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: tr('رمز عبور', 'Password'),
                          helperText: isLogin
                              ? null
                              : tr(
                                  'حداقل ۸ کاراکتر شامل حروف بزرگ و کوچک انگلیسی، عدد و علامت (مثل @#\$)',
                                  'Min 8 chars: uppercase, lowercase, number & symbol (@#\$)',
                                ),
                          helperMaxLines: 2,
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscurePass
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setState(() => obscurePass = !obscurePass),
                          ),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          onPressed: loading ? null : _submit,
                          child: loading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : Text(isLogin
                                  ? tr('ورود', 'Sign In')
                                  : tr('ثبت‌نام و ورود', 'Sign Up')),
                        ),
                      ),
                      if (isLogin) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: _forgotPasswordDialog,
                          child: Text(
                            tr('رمز عبور را فراموش کرده‌اید؟',
                                'Forgot password?'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: () => setState(() => isLogin = !isLogin),
                        child: Text(
                          isLogin
                              ? tr('حساب ندارید؟ ثبت‌نام کنید',
                                  'No account? Sign up')
                              : tr('حساب دارید؟ وارد شوید',
                                  'Have an account? Sign in'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  List<JsonRow> lists = [];
  // فقط کارها و زیروظایفِ نمای فعال در حافظه (برای سرعت فوق‌العاده بالا)
  List<JsonRow> _currentTasks = [];
  List<JsonRow> _currentSubtasks = [];
  Map<String, JsonRow> profilesMap = {};
  Map<String, String> myListRoles = {};
  List<JsonRow> currentListMembers = [];

  // شمارنده دقیق از سمت سرور (بدون خطا و بدون دانلود کل دیتابیس)
  Map<String, int> _listOpenCounts = {};
  int _countAllOpen = 0;
  int _countStarred = 0;
  int _countToday = 0;
  int _countAssigned = 0;

  String? selectedListId;
  String? quickAddTargetListId;
  String smartFilter = 'all';
  String? starredListFilterId;
  String? selectedTaskId;
  String searchQuery = '';
  bool showSearch = false;
  String get sortBy => appSettings.sortBy;

  // انتخاب چندتایی کارها (پشتیبانی از Ctrl و Shift)
  bool selectionMode = false;
  final Set<String> selectedTaskIds = {};
  int? _lastTaskSelectIdx;

  // انتخاب چندتایی لیست‌ها (پشتیبانی از Ctrl و Shift)
  bool listSelectionMode = false;
  final Set<String> selectedListIds = {};
  int? _lastListSelectIdx;

  bool loadingLists = true;
  bool loadingTasks = false;
  bool _restoredLastList = false;
  bool showCompletedTasks = false;
  int totalStorageUsedBytes = 0;

  final quickAddCtrl = TextEditingController();
  final searchCtrl = TextEditingController();
  StreamSubscription? _sessionSub;
  StreamSubscription<List<JsonRow>>? _notifWatchSub;
  RealtimeChannel? _realtimeChannel;
  late final Stream<List<JsonRow>> _notificationsStream;
  final Set<String> _seenNotifIds = {};
  bool _initialNotifsCaptured = false;
  OverlayEntry? _topNotifOverlay;

  String get currentUserId => supabase.auth.currentUser!.id;
  String get currentUserEmail => supabase.auth.currentUser?.email ?? '';
  String get currentUserName =>
      (profilesMap[currentUserId]?['full_name'] as String?) ?? currentUserEmail;
  bool get isSuperAdmin => profilesMap[currentUserId]?['is_super_admin'] == true;
  bool get isStorageLow =>
      (storageQuotaBytes - totalStorageUsedBytes) <= lowStorageThresholdBytes;

  bool _canEditList(String? listId) {
    if (isSuperAdmin) return true;
    if (listId == null) return true;
    final role = myListRoles[listId];
    return role == 'owner' || role == 'member';
  }

  bool _isOwnerOfList(String listId) {
    if (isSuperAdmin) return true;
    if (myListRoles[listId] == 'owner') return true;
    final match = lists.where((l) => l['id'] == listId).firstOrNull;
    return match != null && match['owner_id'] == currentUserId;
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  List<JsonRow> _dedupeById(List<JsonRow> rows) {
    final seen = <String>{};
    final out = <JsonRow>[];
    for (final r in rows) {
      final id = r['id']?.toString();
      if (id != null && seen.add(id)) out.add(r);
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notificationsStream = supabase
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', currentUserId)
        .asBroadcastStream();

    _notifWatchSub = _notificationsStream.listen((rows) {
      if (!_initialNotifsCaptured) {
        _initialNotifsCaptured = true;
        for (final r in rows) {
          final id = r['id']?.toString();
          if (id != null) _seenNotifIds.add(id);
        }
        return;
      }
      for (final r in rows) {
        final id = r['id']?.toString();
        if (id != null && _seenNotifIds.add(id) && r['is_read'] != true) {
          _onIncomingNotification(r);
        }
      }
    });

    appSettings.addListener(_onSettingsChanged);
    _setupRealtimeSync();
    _initSessionWatch();
    _loadInitialData();
    _refreshStorage();
    _checkAndroidPermissions();
    if (kIsWeb) {
      requestWebNotificationPermission();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkForAndroidUpdate(context);
      initAndroidPushNotifications(
        onNotificationTap: (lid, tid, isUpdate) {
          if (isUpdate) {
            checkForAndroidUpdate(context);
          } else {
            _navigateToNotificationTarget(lid, tid);
          }
        },
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAndroidPermissions();
      _loadInitialData(silent: true);
    }
  }

  @override
  void dispose() {
    _topNotifOverlay?.remove();
    _topNotifOverlay = null;
    WidgetsBinding.instance.removeObserver(this);
    appSettings.removeListener(_onSettingsChanged);
    _sessionSub?.cancel();
    _notifWatchSub?.cancel();
    if (_realtimeChannel != null) {
      supabase.removeChannel(_realtimeChannel!);
    }
    quickAddCtrl.dispose();
    searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _navigateToNotificationTarget(String? lid, String? tid) async {
    await _loadInitialData(silent: true);
    if (!mounted) return;
    if (lid != null && lists.any((l) => l['id'] == lid)) {
      _selectList(lid);
    }
    if (tid != null) {
      final allTags = _currentTasks
          .expand((t) => List<String>.from((t['tags'] as List?) ?? []))
          .toSet()
          .toList();
      _openTaskById(tid, allTags);
    }
  }

  void _showTopNotificationBanner({
    required String title,
    required String body,
    String? notifId,
    String? listId,
    String? taskId,
  }) {
    if (!mounted) return;
    _topNotifOverlay?.remove();
    final cs = Theme.of(context).colorScheme;
    final entry = OverlayEntry(
      builder: (ctx) => Positioned(
        top: MediaQuery.of(ctx).padding.top + 12,
        left: 14,
        right: 14,
        child: Material(
          elevation: 10,
          borderRadius: BorderRadius.circular(14),
          color: cs.inverseSurface,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              _topNotifOverlay?.remove();
              _topNotifOverlay = null;
              if (notifId != null) {
                await supabase
                    .from('notifications')
                    .update({'is_read': true}).eq('id', notifId);
              }
              await _navigateToNotificationTarget(listId, taskId);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.notifications_active_rounded,
                      color: cs.inversePrimary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: cs.onInverseSurface,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        if (body.isNotEmpty)
                          Text(
                            body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: cs.onInverseSurface.withAlpha(210),
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (listId != null || taskId != null)
                    TextButton(
                      onPressed: () async {
                        _topNotifOverlay?.remove();
                        _topNotifOverlay = null;
                        if (notifId != null) {
                          await supabase
                              .from('notifications')
                              .update({'is_read': true}).eq('id', notifId);
                        }
                        await _navigateToNotificationTarget(listId, taskId);
                      },
                      child: Text(
                        tr('مشاهده', 'View'),
                        style: TextStyle(
                            color: cs.inversePrimary,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close,
                        size: 18, color: cs.onInverseSurface),
                    onPressed: () {
                      _topNotifOverlay?.remove();
                      _topNotifOverlay = null;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _topNotifOverlay = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
    Future.delayed(const Duration(seconds: 6), () {
      if (_topNotifOverlay == entry) {
        entry.remove();
        _topNotifOverlay = null;
      }
    });
  }

  void _showWebUpdateDialog(String title, String body) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.system_update_alt_rounded,
                color: Color(0xFF16A34A)),
            const SizedBox(width: 8),
            Expanded(child: Text(title)),
          ],
        ),
        content: Text(
          '${body.isNotEmpty ? '$body\n\n' : ''}${tr('برای اعمال تغییرات جدید، کلیدهای Ctrl + F5 را بزنید (یا صفحه مرورگر را رفرش کنید).', 'Press Ctrl + F5 (or refresh the page) to apply the new update.')}',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('متوجه شدم', 'OK')),
          ),
        ],
      ),
    );
  }

  Future<void> _onIncomingNotification(JsonRow notif) async {
    if (notif['user_id'] != currentUserId) return;
    final id = notif['id']?.toString();
    if (id != null) _seenNotifIds.add(id);

    if (appSettings.soundEnabled) {
      try {
        await playTickSound();
      } catch (_) {}
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }

    final title =
        (notif['title'] ?? tr('اعلان جدید', 'New Notification')).toString();
    final body = (notif['body'] ?? '').toString();
    final isAppUpdate =
        title.contains('نسخه جدید') || title.contains('بروزرسانی نسخه وب');

    if (kIsWeb) {
      showWebBrowserNotification(title, body);
    }

    if (isAppUpdate) {
      if (notif['id'] != null) {
        await supabase
            .from('notifications')
            .update({'is_read': true}).eq('id', notif['id']);
      }
      if (!mounted) return;
      if (kIsWeb) {
        _showWebUpdateDialog(title, body);
      } else {
        await checkForAndroidUpdate(context);
      }
      return;
    }

    unawaited(_refreshCounts());
    unawaited(_loadTasksForCurrentView(silent: true));
    if (!mounted) return;

    _showTopNotificationBanner(
      title: title,
      body: body,
      notifId: notif['id'] as String?,
      listId: notif['list_id'] as String?,
      taskId: notif['task_id'] as String?,
    );
  }

  void _setupRealtimeSync() {
    _realtimeChannel = supabase.channel('ha_tasks_live_sync')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'notifications',
        callback: (payload) {
          final rec = JsonRow.from(payload.newRecord);
          final id = rec['id']?.toString();
          if (id != null && !_seenNotifIds.contains(id)) {
            _onIncomingNotification(rec);
          }
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'tasks',
        callback: (payload) {
          if (!mounted) return;
          unawaited(_refreshCounts());
          setState(() {
            if (payload.eventType == PostgresChangeEvent.insert) {
              final rec = JsonRow.from(payload.newRecord);
              if (rec['deleted_at'] == null &&
                  (selectedListId == null ||
                      rec['list_id'] == selectedListId)) {
                _currentTasks.removeWhere((t) => t['id'] == rec['id']);
                _currentTasks.insert(0, rec);
              }
            } else if (payload.eventType == PostgresChangeEvent.update) {
              final rec = JsonRow.from(payload.newRecord);
              if (rec['deleted_at'] != null ||
                  (selectedListId != null &&
                      rec['list_id'] != selectedListId)) {
                _currentTasks.removeWhere((t) => t['id'] == rec['id']);
              } else {
                final idx =
                    _currentTasks.indexWhere((t) => t['id'] == rec['id']);
                if (idx != -1) {
                  _currentTasks[idx] = rec;
                } else if (selectedListId == null ||
                    rec['list_id'] == selectedListId) {
                  _currentTasks.insert(0, rec);
                }
              }
            } else if (payload.eventType == PostgresChangeEvent.delete) {
              final id = payload.oldRecord['id'];
              if (id != null) _currentTasks.removeWhere((t) => t['id'] == id);
            }
          });
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'subtasks',
        callback: (payload) {
          if (!mounted) return;
          final currentIds =
              _currentTasks.map((t) => t['id'] as String).toSet();
          setState(() {
            if (payload.eventType == PostgresChangeEvent.insert) {
              final rec = JsonRow.from(payload.newRecord);
              if (currentIds.contains(rec['task_id'])) {
                _currentSubtasks.removeWhere((s) => s['id'] == rec['id']);
                _currentSubtasks.add(rec);
              }
            } else if (payload.eventType == PostgresChangeEvent.update) {
              final rec = JsonRow.from(payload.newRecord);
              if (currentIds.contains(rec['task_id'])) {
                final idx =
                    _currentSubtasks.indexWhere((s) => s['id'] == rec['id']);
                if (idx != -1) {
                  _currentSubtasks[idx] = rec;
                } else {
                  _currentSubtasks.add(rec);
                }
              }
            } else if (payload.eventType == PostgresChangeEvent.delete) {
              final id = payload.oldRecord['id'];
              if (id != null) {
                _currentSubtasks.removeWhere((s) => s['id'] == id);
              }
            }
          });
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'lists',
        callback: (_) => _loadInitialData(silent: true),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'list_members',
        callback: (_) => _loadInitialData(silent: true),
      )
      ..subscribe();
  }

  Future<void> _checkAndroidPermissions() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await Permission.notification.status;
      if (status.isDenied || status.isPermanentlyDenied) {
        await Permission.notification.request();
      }
      final batStatus = await Permission.ignoreBatteryOptimizations.status;
      if (!batStatus.isGranted) {
        await Permission.ignoreBatteryOptimizations.request();
      }
    } catch (_) {}
  }

  Future<void> _initSessionWatch() async {
    final sid = await registerCurrentSession();
    if (sid == null) return;
    _sessionSub = supabase
        .from('user_sessions')
        .stream(primaryKey: ['id'])
        .eq('id', sid)
        .listen((rows) async {
      if (rows.isNotEmpty && rows.first['is_revoked'] == true) {
        final p = await SharedPreferences.getInstance();
        await p.remove('current_session_row_id');
        await supabase.auth.signOut();
      }
    });
  }

  Future<void> _refreshStorage() async {
    final used = await fetchTotalStorageBytes();
    if (mounted) setState(() => totalStorageUsedBytes = used);
  }

  Future<void> _refreshCounts() async {
    try {
      final res = await supabase.rpc('get_task_counts');
      if (res is Map && mounted) {
        final byListRaw =
            (res['by_list'] is Map) ? Map<String, dynamic>.from(res['by_list']) : {};
        final parsedByList = <String, int>{};
        byListRaw.forEach((k, v) {
          parsedByList[k] = (v as num?)?.toInt() ?? 0;
        });
        setState(() {
          _listOpenCounts = parsedByList;
          _countAllOpen = (res['all'] as num?)?.toInt() ?? 0;
          _countStarred = (res['starred'] as num?)?.toInt() ?? 0;
          _countToday = (res['today'] as num?)?.toInt() ?? 0;
          _countAssigned = (res['assigned'] as num?)?.toInt() ?? 0;
        });
      }
    } catch (_) {}
  }

  // بارگذاری فوق‌سریع فقط کارهای نمای فعلی (بدون دانلود کل دیتابیس)
  Future<void> _loadTasksForCurrentView({bool silent = false}) async {
    final targetListId = selectedListId;
    final targetFilter = smartFilter;
    if (!silent && mounted) setState(() => loadingTasks = true);

    try {
      List<dynamic> rawTasks = [];
      final now = DateTime.now();
      final todayStartIso =
          DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
      final tomorrowStartIso = DateTime(now.year, now.month, now.day + 1)
          .toUtc()
          .toIso8601String();

      if (targetListId != null) {
        rawTasks = await supabase
            .from('tasks')
            .select()
            .eq('list_id', targetListId)
            .isFilter('deleted_at', null)
            .order('sort_order', ascending: true)
            .order('created_at', ascending: false);
      } else if (targetFilter == 'starred') {
        rawTasks = await supabase
            .from('tasks')
            .select()
            .eq('is_starred', true)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false);
      } else if (targetFilter == 'today') {
        rawTasks = await supabase
            .from('tasks')
            .select()
            .gte('due_date', todayStartIso)
            .lt('due_date', tomorrowStartIso)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false);
      } else if (targetFilter == 'overdue') {
        rawTasks = await supabase
            .from('tasks')
            .select()
            .eq('is_completed', false)
            .lt('due_date', todayStartIso)
            .isFilter('deleted_at', null)
            .order('due_date', ascending: true);
      } else if (targetFilter == 'planned') {
        rawTasks = await supabase
            .from('tasks')
            .select()
            .not('due_date', 'is', null)
            .isFilter('deleted_at', null)
            .order('due_date', ascending: true);
      } else if (targetFilter == 'assigned') {
        final directTasks = await supabase
            .from('tasks')
            .select()
            .eq('assigned_to', currentUserId)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false);
        final subRows = await supabase
            .from('subtasks')
            .select('task_id')
            .eq('assigned_to', currentUserId);
        final subTaskIds = (subRows as List)
            .map((e) => e['task_id']?.toString())
            .whereType<String>()
            .toSet()
            .toList();
        List<dynamic> extraTasks = [];
        if (subTaskIds.isNotEmpty) {
          extraTasks = await supabase
              .from('tasks')
              .select()
              .inFilter('id', subTaskIds)
              .isFilter('deleted_at', null);
        }
        rawTasks = [...directTasks, ...extraTasks];
      } else {
        rawTasks = await supabase
            .from('tasks')
            .select()
            .isFilter('deleted_at', null)
            .order('is_completed', ascending: true)
            .order('created_at', ascending: false)
            .limit(400);
      }

      final taskRows = _dedupeById(
          rawTasks.map((e) => JsonRow.from(e as Map)).toList());
      final taskIds = taskRows.map((t) => t['id'] as String).toList();

      List<JsonRow> subRows = [];
      if (taskIds.isNotEmpty) {
        const chunk = 150;
        for (int i = 0; i < taskIds.length; i += chunk) {
          final end = (i + chunk > taskIds.length) ? taskIds.length : i + chunk;
          final part = await supabase
              .from('subtasks')
              .select()
              .inFilter('task_id', taskIds.sublist(i, end));
          subRows.addAll((part as List).map((e) => JsonRow.from(e as Map)));
        }
      }

      if (!mounted) return;
      if (selectedListId != targetListId || smartFilter != targetFilter) return;

      setState(() {
        _currentTasks = taskRows;
        _currentSubtasks = _dedupeById(subRows);
        loadingTasks = false;
        if (targetListId != null) {
          _listOpenCounts[targetListId] =
              taskRows.where((t) => t['is_completed'] != true).length;
        }
      });
    } catch (_) {
      if (mounted) setState(() => loadingTasks = false);
    }
  }

  Future<void> _refreshTasks() async {
    await Future.wait([
      _loadTasksForCurrentView(silent: true),
      _refreshCounts(),
    ]);
  }

  Future<void> _loadInitialData({bool silent = false}) async {
    if (!silent) setState(() => loadingLists = true);
    try {
      final prefs = await SharedPreferences.getInstance();

      final results = await Future.wait<dynamic>([
        supabase.from('profiles').select(),
        supabase
            .from('list_members')
            .select('list_id, role')
            .eq('user_id', currentUserId),
        supabase.from('lists').select().order('created_at', ascending: true),
      ]);

      final profData = results[0] as List;
      final memData = results[1] as List;
      final listData = results[2] as List;

      final map = <String, JsonRow>{};
      for (final p in profData) {
        map[p['id'] as String] = JsonRow.from(p);
      }

      if (map[currentUserId]?['is_active'] == false) {
        await supabase.auth.signOut();
        return;
      }

      final roleMap = <String, String>{};
      for (final m in memData) {
        roleMap[m['list_id'] as String] = m['role'] as String;
      }

      final loadedLists = _dedupeById(
          listData.map((e) => JsonRow.from(e as Map)).toList());

      if (!silent && !_restoredLastList) {
        _restoredLastList = true;
        final savedListId = prefs.getString('last_selected_list_id');
        final savedFilter = prefs.getString('last_smart_filter');
        if (savedListId != null &&
            loadedLists.any((l) => l['id'] == savedListId)) {
          selectedListId = savedListId;
          smartFilter = 'all';
        } else if (savedFilter != null && savedFilter.isNotEmpty) {
          selectedListId = null;
          smartFilter = savedFilter;
        } else if (loadedLists.isNotEmpty) {
          selectedListId = loadedLists.first['id'] as String;
          smartFilter = 'all';
        }
      }

      if (!mounted) return;
      setState(() {
        profilesMap = map;
        myListRoles = roleMap;
        lists = loadedLists;
        if (quickAddTargetListId != null &&
            !lists.any((l) => l['id'] == quickAddTargetListId)) {
          quickAddTargetListId = null;
        }
        selectedListIds.removeWhere((id) => !lists.any((l) => l['id'] == id));
        if (selectedListIds.isEmpty) listSelectionMode = false;
        loadingLists = false;
      });

      if (selectedListId != null) {
        unawaited(_loadMembers(selectedListId!));
      }
      unawaited(_refreshCounts());
      await _loadTasksForCurrentView(silent: silent);
    } catch (e) {
      if (mounted) {
        setState(() => loadingLists = false);
        if (!silent) _showMsg('${tr('خطا در دریافت داده‌ها:', 'Error:')} $e');
      }
    }
  }

  Future<void> _loadMembers(String listId) async {
    try {
      final data = await supabase
          .from('list_members')
          .select('id, role, user_id, profiles(id, email, full_name, username)')
          .eq('list_id', listId);
      if (mounted && selectedListId == listId) {
        setState(() => currentListMembers = List<JsonRow>.from(data));
      }
    } catch (_) {}
  }

  void _selectList(String? listId, {String filter = 'all'}) {
    setState(() {
      selectedListId = listId;
      smartFilter = filter;
      starredListFilterId = null;
      selectedTaskId = null;
      currentListMembers = [];
      selectionMode = false;
      selectedTaskIds.clear();
      _lastTaskSelectIdx = null;
      _currentTasks = [];
      _currentSubtasks = [];
    });
    if (listId != null) _loadMembers(listId);
    _loadTasksForCurrentView();
    SharedPreferences.getInstance().then((p) {
      if (listId != null) {
        p.setString('last_selected_list_id', listId);
        p.remove('last_smart_filter');
      } else {
        p.remove('last_selected_list_id');
        p.setString('last_smart_filter', filter);
      }
    });
  }

  void _toggleListSelection(String listId, {int? index, List<JsonRow>? ordered}) {
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    setState(() {
      if (isShift &&
          index != null &&
          _lastListSelectIdx != null &&
          ordered != null) {
        listSelectionMode = true;
        final start =
            _lastListSelectIdx! < index ? _lastListSelectIdx! : index;
        final end = _lastListSelectIdx! > index ? _lastListSelectIdx! : index;
        for (int i = start; i <= end; i++) {
          selectedListIds.add(ordered[i]['id'] as String);
        }
      } else {
        if (selectedListIds.contains(listId)) {
          selectedListIds.remove(listId);
          if (selectedListIds.isEmpty) listSelectionMode = false;
        } else {
          listSelectionMode = true;
          selectedListIds.add(listId);
        }
        _lastListSelectIdx = index;
      }
    });
  }

  void _exitListSelectionMode() {
    setState(() {
      listSelectionMode = false;
      selectedListIds.clear();
      _lastListSelectIdx = null;
    });
  }

  void _openTaskById(String taskId, List<String> allTags) {
    final isDesktop = MediaQuery.of(context).size.width >= 920;
    final task = _currentTasks.where((t) => t['id'] == taskId).firstOrNull;
    final canEdit = _canEditList(task?['list_id'] as String?);
    if (isDesktop) {
      setState(() => selectedTaskId = taskId);
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(tr('جزئیات کار', 'Task Details'))),
            body: TaskDetailPanel(
              taskId: taskId,
              profilesMap: profilesMap,
              existingTags: allTags,
              canEdit: canEdit,
              onStorageChanged: _refreshStorage,
              onTaskChanged: _refreshTasks,
              onDeleted: () {
                Navigator.pop(context);
                _refreshTasks();
              },
            ),
          ),
        ),
      ).then((_) => _refreshTasks());
    }
  }

  void _toggleTaskSelection(
    String taskId, {
    int? index,
    List<JsonRow>? ordered,
  }) {
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    setState(() {
      if (isShift &&
          index != null &&
          _lastTaskSelectIdx != null &&
          ordered != null) {
        selectionMode = true;
        final start =
            _lastTaskSelectIdx! < index ? _lastTaskSelectIdx! : index;
        final end = _lastTaskSelectIdx! > index ? _lastTaskSelectIdx! : index;
        for (int i = start; i <= end; i++) {
          selectedTaskIds.add(ordered[i]['id'] as String);
        }
      } else {
        if (selectedTaskIds.contains(taskId)) {
          selectedTaskIds.remove(taskId);
          if (selectedTaskIds.isEmpty) selectionMode = false;
        } else {
          selectionMode = true;
          selectedTaskIds.add(taskId);
        }
        _lastTaskSelectIdx = index;
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      selectionMode = false;
      selectedTaskIds.clear();
      _lastTaskSelectIdx = null;
    });
  }

  List<String> _getEditableSelectedTaskIds() {
    final taskMap = {for (final t in _currentTasks) t['id'] as String: t};
    return selectedTaskIds.where((id) {
      final t = taskMap[id];
      if (t == null) return false;
      return _canEditList(t['list_id'] as String?);
    }).toList();
  }

  Future<void> _bulkMoveTasks() async {
    final editableIds = _getEditableSelectedTaskIds();
    if (editableIds.isEmpty) {
      _showMsg(tr('دسترسی ویرایش برای کارهای انتخاب‌شده ندارید.',
          'No editable tasks selected.'));
      return;
    }

    final editableLists =
        lists.where((l) => _canEditList(l['id'] as String)).toList();
    String? targetId =
        editableLists.isNotEmpty ? editableLists.first['id'] as String : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr(
            'انتقال ${toPersianDigits(editableIds.length.toString())} کار انتخاب‌شده',
            'Move ${editableIds.length} Selected Tasks',
          )),
          content: DropdownButtonFormField<String?>(
            value: targetId,
            isExpanded: true,
            items: [
              DropdownMenuItem<String?>(
                value: null,
                child:
                    Text(tr('بدون لیست (فقط همه کارها)', 'No List (All Tasks)')),
              ),
              ...editableLists.map((l) => DropdownMenuItem<String?>(
                    value: l['id'] as String,
                    child: Text(l['title'] as String),
                  )),
            ],
            onChanged: (v) => setD(() => targetId = v),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('انصراف', 'Cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('انتقال', 'Move'))),
          ],
        ),
      ),
    );
    if (ok != true) return;

    await supabase
        .from('tasks')
        .update({'list_id': targetId}).inFilter('id', editableIds);

    _exitSelectionMode();
    await _refreshTasks();
    _showMsg(tr(
      '${toPersianDigits(editableIds.length.toString())} کار با موفقیت منتقل شد.',
      'Moved ${editableIds.length} tasks.',
    ));
  }

  Future<void> _bulkDeleteTasks() async {
    final editableIds = _getEditableSelectedTaskIds();
    if (editableIds.isEmpty) {
      _showMsg(tr('دسترسی حذف برای کارهای انتخاب‌شده ندارید.',
          'No deletable tasks selected.'));
      return;
    }

    final count = editableIds.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('حذف گروهی کارها', 'Delete Selected Tasks')),
        content: Text(
          tr(
            '${toPersianDigits(count.toString())} کار انتخاب‌شده به سطل زباله منتقل شوند؟',
            'Move $count selected tasks to Trash?',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('انصراف', 'Cancel'))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('حذف همه', 'Delete All'))),
        ],
      ),
    );
    if (confirm != true) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    await supabase.from('tasks').update({
      'deleted_at': nowIso,
      'deleted_by': currentUserId,
    }).inFilter('id', editableIds);

    if (selectedTaskId != null && editableIds.contains(selectedTaskId)) {
      selectedTaskId = null;
    }
    _exitSelectionMode();
    await _refreshTasks();
    _showMsg(tr(
      '${toPersianDigits(count.toString())} کار به سطل زباله منتقل شد.',
      'Moved $count tasks to Trash.',
    ));
  }

  Future<void> _renameListDialog(JsonRow list) async {
    final lid = list['id'] as String;
    if (!_isOwnerOfList(lid)) {
      _showMsg(tr('فقط مدیر اصلی لیست می‌تواند نام لیست را تغییر دهد.',
          'Only list owner can rename this list.'));
      return;
    }
    final ctrl = TextEditingController(text: (list['title'] ?? '').toString());
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تغییر نام لیست', 'Rename List')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          decoration: InputDecoration(
            labelText: tr('نام جدید لیست', 'New list name'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(tr('ذخیره', 'Save')),
          ),
        ],
      ),
    );
    if (newTitle == null || newTitle.isEmpty || newTitle == list['title']) {
      return;
    }
    try {
      await supabase.from('lists').update({'title': newTitle}).eq('id', lid);
      if (mounted) {
        setState(() {
          final idx = lists.indexWhere((l) => l['id'] == lid);
          if (idx != -1) lists[idx]['title'] = newTitle;
        });
      }
      _showMsg(tr('نام لیست تغییر کرد.', 'List renamed.'));
    } catch (e) {
      _showMsg('$e');
    }
  }

  Future<void> _showQuickAddTaskDialog() async {
    final titleCtrl = TextEditingController();
    final editableLists =
        lists.where((l) => _canEditList(l['id'] as String)).toList();
    String? targetList = selectedListId ??
        (editableLists.isNotEmpty ? editableLists.first['id'] as String : null);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('افزودن کار جدید', 'New Task')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                autofocus: true,
                onSubmitted: (_) async {
                  final t = titleCtrl.text.trim();
                  if (t.isEmpty) return;
                  Navigator.pop(ctx);
                  await _addTask(
                      overrideTitle: t,
                      overrideListId: targetList,
                      useOverrideList: true);
                },
                decoration: InputDecoration(
                  labelText: tr('عنوان کار', 'Task title'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                value: targetList,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: tr('انتخاب لیست', 'Select list'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                        tr('بدون لیست (فقط همه کارها)', 'No list (All Tasks)')),
                  ),
                  ...editableLists.map((l) => DropdownMenuItem<String?>(
                        value: l['id'] as String,
                        child: Text((l['title'] ?? '').toString()),
                      )),
                ],
                onChanged: (v) => setD(() => targetList = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                final t = titleCtrl.text.trim();
                if (t.isEmpty) return;
                Navigator.pop(ctx);
                await _addTask(
                    overrideTitle: t,
                    overrideListId: targetList,
                    useOverrideList: true);
              },
              child: Text(tr('ثبت', 'Add')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createListDialog() async {
    final ctrl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('ساخت لیست کاری جدید', 'New List')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          decoration: InputDecoration(
            hintText: tr(
                'نام لیست را بنویسید و Enter بزنید...', 'List title + Enter...'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(tr('ساخت لیست', 'Create')),
          ),
        ],
      ),
    );

    if (title != null && title.isNotEmpty) {
      try {
        final inserted = await supabase
            .from('lists')
            .insert({
              'title': title,
              'owner_id': currentUserId,
              'created_by_name': currentUserName,
            })
            .select()
            .single();
        await _loadInitialData(silent: true);
        _selectList(inserted['id'] as String);
      } catch (e) {
        _showMsg('${tr('خطا در ساخت لیست:', 'Error:')} $e');
      }
    }
  }

  Future<void> _copyListDialog(JsonRow list) async {
    final ctrl = TextEditingController(text: '${list['title']} (کپی)');
    bool includeTasks = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('کپی کردن لیست', 'Copy List')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                decoration: InputDecoration(
                  labelText: tr('نام لیست جدید', 'New List Name'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              RadioListTile<bool>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(tr('همراه با تسک‌ها و زیروظایف (تیک‌نخورده)',
                    'With tasks & subtasks (unchecked)')),
                value: true,
                groupValue: includeTasks,
                onChanged: (v) => setD(() => includeTasks = v!),
              ),
              RadioListTile<bool>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                    tr('فقط خود لیست (بدون تسک‌ها)', 'Empty list (no tasks)')),
                value: false,
                groupValue: includeTasks,
                onChanged: (v) => setD(() => includeTasks = v!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('کپی', 'Copy')),
            ),
          ],
        ),
      ),
    );

    if (ok != true || ctrl.text.trim().isEmpty) return;
    try {
      final newList = await supabase
          .from('lists')
          .insert({
            'title': ctrl.text.trim(),
            'owner_id': currentUserId,
            'created_by_name': currentUserName,
          })
          .select('id')
          .single();
      final newListId = newList['id'] as String;

      if (includeTasks) {
        final origTasks = await supabase
            .from('tasks')
            .select()
            .eq('list_id', list['id'])
            .isFilter('deleted_at', null);
        for (final t in origTasks) {
          final createdTask = await supabase
              .from('tasks')
              .insert({
                'list_id': newListId,
                'title': t['title'],
                'notes': t['notes'] ?? '',
                'priority': t['priority'] ?? 'normal',
                'tags': t['tags'] ?? [],
                'is_completed': false,
                'created_by': currentUserId,
                'created_by_name': currentUserName,
              })
              .select('id')
              .single();
          final origSubs = await supabase
              .from('subtasks')
              .select('title')
              .eq('task_id', t['id']);
          for (final s in origSubs) {
            await supabase.from('subtasks').insert({
              'task_id': createdTask['id'],
              'title': s['title'],
              'is_completed': false,
            });
          }
        }
      }
      await _loadInitialData(silent: true);
      _selectList(newListId);
      _showMsg(tr('لیست با موفقیت کپی شد.', 'List copied.'));
    } catch (e) {
      _showMsg('$e');
    }
  }

  Future<void> _deleteListsFlow(List<JsonRow> targetLists) async {
    final deletable =
        targetLists.where((l) => _isOwnerOfList(l['id'] as String)).toList();
    if (deletable.isEmpty) {
      _showMsg(tr('فقط مدیر اصلی لیست یا مدیر کل می‌تواند لیست را حذف کند.',
          'Only list owner or Super Admin can delete lists.'));
      return;
    }

    final targetIds = deletable.map((l) => l['id'] as String).toList();
    final activeTasksCount = targetIds.fold<int>(
        0, (sum, id) => sum + (_listOpenCounts[id] ?? 0));

    bool deleteTasks = false;
    final isSingle = deletable.length == 1;
    final headerTitle = isSingle
        ? tr('حذف لیست «${deletable.first['title']}»',
            'Delete "${deletable.first['title']}"')
        : tr(
            'حذف ${toPersianDigits(deletable.length.toString())} لیست انتخاب‌شده',
            'Delete ${deletable.length} Selected Lists',
          );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(headerTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                activeTasksCount > 0
                    ? tr(
                        '${toPersianDigits(activeTasksCount.toString())} کار باز داخل این لیست${isSingle ? '' : '‌ها'} وجود دارد. با کارهای داخل آن چه کار کنیم؟',
                        'There are $activeTasksCount open tasks inside. What should happen to them?',
                      )
                    : tr(
                        'آیا از حذف این لیست${isSingle ? '' : '‌ها'} مطمئن هستید؟',
                        'Are you sure you want to delete?',
                      ),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              RadioListTile<bool>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(tr(
                  'فقط لیست پاک شود و کارها به «همه کارها» منتقل شوند',
                  'Delete list only; keep tasks in All Tasks',
                )),
                value: false,
                groupValue: deleteTasks,
                onChanged: (v) => setD(() => deleteTasks = v!),
              ),
              RadioListTile<bool>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr(
                    'لیست همراه با تمام کارهای داخل آن حذف شود (انتقال به سطل زباله)',
                    'Delete list AND move all its tasks to Trash',
                  ),
                  style: const TextStyle(color: Colors.red),
                ),
                value: true,
                groupValue: deleteTasks,
                onChanged: (v) => setD(() => deleteTasks = v!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('تأیید و حذف', 'Delete')),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    try {
      final deletedCount = await supabase.rpc('delete_lists_smart', params: {
        'target_list_ids': targetIds,
        'delete_tasks': deleteTasks,
      });

      final countNum = (deletedCount as num?)?.toInt() ?? 0;
      if (countNum <= 0) {
        _showMsg(tr('حذف انجام نشد.', 'Delete failed.'));
        return;
      }

      if (mounted) {
        setState(() {
          lists.removeWhere((l) => targetIds.contains(l['id']));
          for (final id in targetIds) {
            myListRoles.remove(id);
            _listOpenCounts.remove(id);
          }
          if (selectedListId != null && targetIds.contains(selectedListId)) {
            selectedListId = null;
            selectedTaskId = null;
          }
          if (quickAddTargetListId != null &&
              targetIds.contains(quickAddTargetListId)) {
            quickAddTargetListId = null;
          }
          listSelectionMode = false;
          selectedListIds.clear();
        });
      }

      _showMsg(
        deleteTasks
            ? tr('لیست و کارهای داخل آن حذف شدند.', 'List and its tasks deleted.')
            : tr('لیست حذف شد و کارهای آن به «همه کارها» منتقل شدند.',
                'List deleted; tasks moved to All Tasks.'),
      );
      await _refreshTasks();
      await _refreshStorage();
    } catch (e) {
      _showMsg('${tr('خطا در حذف لیست:', 'Delete error:')} $e');
    }
  }

  Future<void> _transferListOwnerDialog(JsonRow list) async {
    final members = await supabase
        .from('list_members')
        .select('user_id, role, profiles(full_name, email)')
        .eq('list_id', list['id']);
    final candidates = List<JsonRow>.from(members)
        .where((m) => m['user_id'] != list['owner_id'])
        .toList();
    if (!mounted) return;
    if (candidates.isEmpty) {
      _showMsg(tr('ابتدا همکار دیگری را به این لیست اضافه کنید.',
          'Add another member first.'));
      return;
    }

    String selectedUid = candidates.first['user_id'] as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('تغییر مدیر اصلی لیست', 'Transfer List Owner')),
          content: DropdownButtonFormField<String>(
            value: selectedUid,
            items: candidates.map((m) {
              final p = m['profiles'] as JsonRow?;
              return DropdownMenuItem(
                value: m['user_id'] as String,
                child: Text('${p?['full_name'] ?? ''} (${p?['email'] ?? ''})'),
              );
            }).toList(),
            onChanged: (v) => setD(() => selectedUid = v!),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('انتقال مدیریت', 'Transfer')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await supabase.rpc('transfer_list_owner', params: {
        'target_list_id': list['id'],
        'new_owner_id': selectedUid,
      });
      await _loadInitialData(silent: true);
      _showMsg(tr('مدیر اصلی لیست تغییر کرد.', 'List owner updated.'));
    } catch (e) {
      _showMsg('$e');
    }
  }

  Future<void> _cleanupCompletedFilesForList(JsonRow list) async {
    final files = await supabase
        .from('task_attachments')
        .select(
            'id, file_name, file_path, file_size, tasks!inner(list_id, is_completed)')
        .eq('tasks.list_id', list['id'])
        .eq('tasks.is_completed', true);
    final items = List<JsonRow>.from(files);
    if (!mounted) return;
    if (items.isEmpty) {
      _showMsg(tr('فایل اضافه‌ای در کارهای تیک‌خورده این لیست وجود ندارد.',
          'No files in completed tasks of this list.'));
      return;
    }
    final totalSize = items.fold<int>(
        0, (s, f) => s + ((f['file_size'] as num?)?.toInt() ?? 0));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
            tr('پاکسازی فایل‌های کارهای تیک‌خورده', 'Cleanup Completed Files')),
        content: Text(
          tr(
            '${toPersianDigits(items.length.toString())} فایل (مجموعاً ${formatBytes(totalSize)}) در کارهای تیک‌خورده لیست «${list['title']}» پاک شوند؟',
            'Delete ${items.length} files (${formatBytes(totalSize)}) from completed tasks?',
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
            child: Text(tr('پاکسازی', 'Clean Up')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final paths = items.map((f) => f['file_path'] as String).toList();
    final ids = items.map((f) => f['id'] as String).toList();
    await supabase.storage.from('task-files').remove(paths);
    await supabase.from('task_attachments').delete().inFilter('id', ids);
    await _refreshStorage();
    _showMsg(tr('فایل‌های اضافی پاکسازی شدند.', 'Files cleaned up.'));
  }

  Future<void> _customizeListPersonalDialog(JsonRow list) async {
    final lid = list['id'] as String;
    String? folder = appSettings.listToFolder[lid];
    int? colorVal = appSettings.listColors[lid];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('فولدر و رنگ شخصی لیست', 'Personal Folder & Color')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String?>(
                value: appSettings.personalFolders.contains(folder)
                    ? folder
                    : null,
                decoration: InputDecoration(
                  labelText: tr('انتخاب فولدر شخصی', 'Personal Folder'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(tr('بدون فولدر (اصلی)', 'No Folder')),
                  ),
                  ...appSettings.personalFolders.map(
                    (f) => DropdownMenuItem<String?>(value: f, child: Text(f)),
                  ),
                ],
                onChanged: (v) => setD(() => folder = v),
              ),
              const SizedBox(height: 16),
              Text(tr('رنگ شخصی لیست:', 'Personal Color:')),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(tr('پیش‌فرض', 'Default')),
                    selected: colorVal == null,
                    onSelected: (_) => setD(() => colorVal = null),
                  ),
                  ...listColorOptions.map((c) => InkWell(
                        onTap: () => setD(() => colorVal = c.toARGB32()),
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: c,
                          child: colorVal == c.toARGB32()
                              ? const Icon(Icons.check,
                                  color: Colors.white, size: 16)
                              : null,
                        ),
                      )),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                await appSettings.assignListFolder(lid, folder);
                await appSettings.setListColor(lid, colorVal);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(tr('ذخیره', 'Save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showListContextMenu(Offset pos, JsonRow list) async {
    final lid = list['id'] as String;
    final owner = _isOwnerOfList(lid);
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx + 1, pos.dy + 1),
      items: [
        if (owner)
          PopupMenuItem(
            value: 'rename',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.edit_outlined),
              title: Text(tr('تغییر نام لیست', 'Rename List')),
            ),
          ),
        PopupMenuItem(
          value: 'select',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.checklist_rtl_rounded),
            title: Text(tr('انتخاب چندتایی لیست‌ها', 'Select Multiple Lists')),
          ),
        ),
        PopupMenuItem(
          value: 'copy',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.copy_rounded),
            title: Text(tr('کپی کردن لیست', 'Copy List')),
          ),
        ),
        PopupMenuItem(
          value: 'personal',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.palette_outlined),
            title: Text(tr('فولدر و رنگ شخصی', 'Personal Folder/Color')),
          ),
        ),
        PopupMenuItem(
          value: 'csv',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.table_view_outlined),
            title: Text(tr('خروجی گزارش اکسل (CSV)', 'Export CSV')),
          ),
        ),
        if (owner) ...[
          PopupMenuItem(
            value: 'transfer',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.swap_horiz_rounded),
              title: Text(tr('تغییر مدیر اصلی لیست', 'Transfer Owner')),
            ),
          ),
          PopupMenuItem(
            value: 'cleanup',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.cleaning_services_outlined,
                  color: Colors.orange),
              title: Text(tr('پاکسازی فایل‌های تیک‌خورده', 'Cleanup Done Files')),
            ),
          ),
          PopupMenuItem(
            value: 'delete',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: Text(tr('حذف لیست', 'Delete List'),
                  style: const TextStyle(color: Colors.red)),
            ),
          ),
        ],
      ],
    );

    if (selected == 'rename') await _renameListDialog(list);
    if (selected == 'select') _toggleListSelection(lid);
    if (selected == 'copy') await _copyListDialog(list);
    if (selected == 'personal') await _customizeListPersonalDialog(list);
    if (selected == 'transfer') await _transferListOwnerDialog(list);
    if (selected == 'cleanup') await _cleanupCompletedFilesForList(list);
    if (selected == 'delete') await _deleteListsFlow([list]);
    if (selected == 'csv' && mounted) {
      final rows = await supabase
          .from('tasks')
          .select()
          .eq('list_id', lid)
          .isFilter('deleted_at', null);
      if (mounted) {
        await exportTasksCsvToClipboard(
          context,
          list['title'] as String,
          List<JsonRow>.from(rows),
          profilesMap,
        );
      }
    }
  }

  Future<void> _showTaskContextMenu(Offset pos, JsonRow task) async {
    if (!_canEditList(task['list_id'] as String?)) return;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx + 1, pos.dy + 1),
      items: [
        PopupMenuItem(
          value: 'select',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.checklist_rtl_rounded),
            title: Text(tr('انتخاب چندتایی', 'Select Multiple')),
          ),
        ),
        PopupMenuItem(
          value: 'move',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.drive_file_move_outline),
            title: Text(tr('انتقال به لیست دیگر', 'Move to Another List')),
          ),
        ),
        PopupMenuItem(
          value: 'copy',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.copy_rounded),
            title: Text(tr('کپی کردن کار', 'Duplicate Task')),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: Text(tr('انتقال به سطل زباله', 'Move to Trash'),
                style: const TextStyle(color: Colors.red)),
          ),
        ),
      ],
    );

    if (selected == 'select') {
      _toggleTaskSelection(task['id'] as String);
    } else if (selected == 'copy') {
      await supabase.from('tasks').insert({
        'list_id': task['list_id'],
        'title': '${task['title']} (کپی)',
        'notes': task['notes'] ?? '',
        'priority': task['priority'] ?? 'normal',
        'tags': task['tags'] ?? [],
        'created_by': currentUserId,
        'created_by_name': currentUserName,
      });
      await _refreshTasks();
      _showMsg(tr('کار کپی شد.', 'Task duplicated.'));
    } else if (selected == 'move') {
      final editableLists =
          lists.where((l) => _canEditList(l['id'] as String)).toList();
      if (!mounted) return;
      String? targetId = editableLists.isNotEmpty
          ? editableLists.first['id'] as String
          : null;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(tr('انتقال کار به لیست دیگر', 'Move Task')),
            content: DropdownButtonFormField<String?>(
              value: targetId,
              isExpanded: true,
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                      tr('بدون لیست (فقط همه کارها)', 'No List (All Tasks)')),
                ),
                ...editableLists.map((l) => DropdownMenuItem<String?>(
                      value: l['id'] as String,
                      child: Text(l['title'] as String),
                    )),
              ],
              onChanged: (v) => setD(() => targetId = v),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr('انصراف', 'Cancel'))),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr('انتقال', 'Move'))),
            ],
          ),
        ),
      );
      if (ok == true) {
        await supabase
            .from('tasks')
            .update({'list_id': targetId}).eq('id', task['id']);
        await _refreshTasks();
        _showMsg(tr('کار منتقل شد.', 'Task moved.'));
      }
    } else if (selected == 'delete') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('انتقال به سطل زباله', 'Move to Trash')),
          content: Text(
            tr(
              'این تسک، یادداشت‌ها و فایل‌های آن تا ۳۰ روز در سطل زباله باقی می‌مانند و سپس به‌صورت خودکار پاک می‌شوند. ادامه می‌دهید؟',
              'Task, notes, and files remain in Trash for 30 days before automatic removal.',
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('انصراف', 'Cancel'))),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('حذف', 'Delete'))),
          ],
        ),
      );
      if (confirm == true) {
        await supabase.from('tasks').update({
          'deleted_at': DateTime.now().toUtc().toIso8601String(),
          'deleted_by': currentUserId,
        }).eq('id', task['id']);
        if (selectedTaskId == task['id']) selectedTaskId = null;
        await _refreshTasks();
      }
    }
  }

  Future<void> _showMembersDialog() async {
    if (selectedListId == null) return;
    final emailCtrl = TextEditingController();
    String selectedRole = 'member';
    String? dialogMsg;
    bool dialogIsError = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          title: Text(tr('اعضای لیست و سطح دسترسی', 'List Members & Roles')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dialogMsg != null) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: dialogIsError
                          ? Colors.red.shade50
                          : Colors.green.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: dialogIsError
                            ? Colors.red.shade400
                            : Colors.green.shade400,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          dialogIsError
                              ? Icons.error_outline
                              : Icons.check_circle_outline,
                          size: 18,
                          color: dialogIsError
                              ? Colors.red.shade700
                              : Colors.green.shade700,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            dialogMsg!,
                            style: TextStyle(
                              fontSize: 12,
                              color: dialogIsError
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
                          onPressed: () => setD(() => dialogMsg = null),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_canEditList(selectedListId)) ...[
                  TextField(
                    controller: emailCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      hintText:
                          tr('ایمیل یا آی‌دی همکار', 'Employee email or ID'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: selectedRole,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            DropdownMenuItem(
                                value: 'member',
                                child: Text(tr('عضو (ویرایش)', 'Member'))),
                            DropdownMenuItem(
                                value: 'viewer',
                                child:
                                    Text(tr('ناظر (فقط‌خواندنی)', 'Viewer'))),
                          ],
                          onChanged: (v) => setD(() => selectedRole = v!),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final query = emailCtrl.text
                              .trim()
                              .toLowerCase()
                              .replaceFirst('@', '');
                          if (query.isEmpty) return;
                          setD(() => dialogMsg = null);
                          try {
                            final user = query.contains('@')
                                ? await supabase
                                    .from('profiles')
                                    .select()
                                    .ilike('email', query)
                                    .maybeSingle()
                                : await supabase
                                    .from('profiles')
                                    .select()
                                    .ilike('username', query)
                                    .maybeSingle();
                            if (user == null) {
                              setD(() {
                                dialogMsg = tr(
                                  'کاربری با این ایمیل یا آی‌دی پیدا نشد.',
                                  'User not found.',
                                );
                                dialogIsError = true;
                              });
                              return;
                            }
                            await supabase.from('list_members').insert({
                              'list_id': selectedListId,
                              'user_id': user['id'],
                              'role': selectedRole,
                            });
                            await sendAppNotification(
                              targetUserId: user['id'] as String,
                              title: tr('دعوت به لیست جدید', 'Added to a list'),
                              body: _getHeaderTitle(),
                              listId: selectedListId,
                            );
                            emailCtrl.clear();
                            await _loadMembers(selectedListId!);
                            setD(() {
                              dialogMsg = tr(
                                '«${user['full_name'] ?? user['email']}» با موفقیت به لیست اضافه شد.',
                                'Member added successfully.',
                              );
                              dialogIsError = false;
                            });
                          } catch (_) {
                            setD(() {
                              dialogMsg = tr('این کاربر قبلاً عضو لیست است.',
                                  'Already a member.');
                              dialogIsError = true;
                            });
                          }
                        },
                        child: Text(tr('افزودن', 'Add')),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                ],
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: currentListMembers.length,
                    itemBuilder: (_, i) {
                      final m = currentListMembers[i];
                      final prof = m['profiles'] as JsonRow?;
                      final name = prof?['full_name'] ?? 'کاربر';
                      final email = prof?['email'] ?? '';
                      final uname = (prof?['username'] ?? '').toString();
                      final role = m['role'] as String;
                      final roleFa = role == 'owner'
                          ? tr('مدیر', 'Owner')
                          : (role == 'viewer'
                              ? tr('ناظر (فقط‌خواندنی)', 'Viewer')
                              : tr('عضو', 'Member'));
                      return ListTile(
                        dense: true,
                        title: Text('$name ($roleFa)'),
                        subtitle: Text(
                            '${uname.isNotEmpty ? '@$uname • ' : ''}$email'),
                        trailing: (role != 'owner' &&
                                _isOwnerOfList(selectedListId!))
                            ? IconButton(
                                icon: const Icon(Icons.person_remove_outlined,
                                    color: Colors.red, size: 20),
                                onPressed: () async {
                                  await supabase
                                      .from('list_members')
                                      .delete()
                                      .eq('id', m['id']);
                                  await _loadMembers(selectedListId!);
                                  setD(() {
                                    dialogMsg = tr(
                                        'عضو از لیست حذف شد.', 'Member removed.');
                                    dialogIsError = false;
                                  });
                                },
                              )
                            : null,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('بستن', 'Close'))),
          ],
        ),
      ),
    );
  }

  // پنجره اعلان‌ها: دکمه «خواندن همه» بدون بستن پنجره همه را خوانده می‌کند
  Future<void> _showNotificationsDialog(List<String> allTags) async {
    final rows = await supabase
        .from('notifications')
        .select()
        .eq('user_id', currentUserId)
        .order('created_at', ascending: false)
        .limit(40);
    final items = List<JsonRow>.from(rows);
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          title: Row(
            children: [
              const Icon(Icons.notifications_active_outlined),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('اعلان‌ها و منشن‌ها', 'Notifications'))),
              TextButton(
                onPressed: () async {
                  await supabase
                      .from('notifications')
                      .update({'is_read': true}).eq('user_id', currentUserId);
                  setD(() {
                    for (final n in items) {
                      n['is_read'] = true;
                    }
                  });
                },
                child: Text(tr('خواندن همه', 'Mark all read')),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: items.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child:
                        Text(tr('اعلان جدیدی وجود ندارد.', 'No notifications.')),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final n = items[i];
                        final unread = n['is_read'] != true;
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            unread
                                ? Icons.circle
                                : Icons.notifications_none_rounded,
                            size: unread ? 10 : 18,
                            color: unread ? Colors.red : Colors.grey,
                          ),
                          title: Text(
                            (n['title'] ?? '').toString(),
                            style: TextStyle(
                              fontWeight:
                                  unread ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                          subtitle: Text(
                            '${n['body'] ?? ''}\n${formatAppDate(n['created_at'] as String?, withTime: true)}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded,
                              size: 18, color: Colors.grey),
                          onTap: () async {
                            await supabase
                                .from('notifications')
                                .update({'is_read': true}).eq('id', n['id']);
                            if (ctx.mounted) Navigator.pop(ctx);
                            await _navigateToNotificationTarget(
                              n['list_id'] as String?,
                              n['task_id'] as String?,
                            );
                          },
                        );
                      },
                    ),
                  ),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('بستن', 'Close'))),
          ],
        ),
      ),
    );
  }

  Future<void> _addTask({
    String? overrideTitle,
    String? overrideListId,
    bool useOverrideList = false,
  }) async {
    final title = (overrideTitle ?? quickAddCtrl.text).trim();
    if (title.isEmpty) return;
    final targetListId = useOverrideList
        ? overrideListId
        : (selectedListId ?? quickAddTargetListId);
    if (targetListId != null && !_canEditList(targetListId)) {
      _showMsg(
          tr('دسترسی شما در این لیست فقط خواندنی است.', 'View-only access.'));
      return;
    }
    if (overrideTitle == null) quickAddCtrl.clear();
    try {
      final now = DateTime.now();
      final payload = <String, dynamic>{
        'list_id': targetListId,
        'title': title,
        'sort_order': 0,
        'created_by': currentUserId,
        'created_by_name': currentUserName,
      };
      if (selectedListId == null && smartFilter == 'today') {
        payload['due_date'] =
            DateTime.utc(now.year, now.month, now.day, 12).toIso8601String();
      }
      if (selectedListId == null && smartFilter == 'starred') {
        payload['is_starred'] = true;
      }
      final inserted = await supabase
          .from('tasks')
          .insert(payload)
          .select()
          .single();
      if (mounted) {
        setState(() {
          if (selectedListId == null ||
              inserted['list_id'] == selectedListId) {
            _currentTasks.removeWhere((t) => t['id'] == inserted['id']);
            _currentTasks.insert(0, JsonRow.from(inserted));
          }
        });
      }
      unawaited(_refreshCounts());
    } catch (e) {
      _showMsg('$e');
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _getHeaderTitle() {
    if (selectedListId != null) {
      final found = lists.where((l) => l['id'] == selectedListId);
      if (found.isNotEmpty) return found.first['title'] as String;
    }
    switch (smartFilter) {
      case 'today':
        return tr('سررسید امروز', 'Due Today');
      case 'overdue':
        return tr('تاریخ‌گذشته‌ها', 'Overdue');
      case 'starred':
        return tr('کارهای ستاره‌دار', 'Starred');
      case 'assigned':
        return tr('واگذارشده به من', 'Assigned to Me');
      case 'planned':
        return tr('برنامه‌ریزی‌شده‌ها', 'Planned');
      default:
        return tr('همه کارها', 'All Tasks');
    }
  }

  bool _isOverdue(DateTime dt) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    return dt.isBefore(todayStart);
  }

  List<JsonRow> _getFilteredTasks() {
    var filtered = _currentTasks.where((t) {
      if (t['deleted_at'] != null) return false;
      if (selectedListId == null &&
          smartFilter == 'starred' &&
          starredListFilterId != null &&
          t['list_id'] != starredListFilterId) {
        return false;
      }
      return true;
    }).toList();

    if (searchQuery.trim().isNotEmpty) {
      final q = searchQuery.trim().toLowerCase();
      filtered = filtered.where((t) {
        final title = (t['title'] ?? '').toString().toLowerCase();
        final notes = (t['notes'] ?? '').toString().toLowerCase();
        final tags = ((t['tags'] as List?) ?? []).join(' ').toLowerCase();
        return title.contains(q) || notes.contains(q) || tags.contains(q);
      }).toList();
    }

    int prioWeight(String? p) => p == 'urgent' ? 0 : (p == 'medium' ? 1 : 2);
    filtered.sort((a, b) {
      if (sortBy == 'manual') {
        final oa = (a['sort_order'] as num?)?.toInt() ?? 0;
        final ob = (b['sort_order'] as num?)?.toInt() ?? 0;
        if (oa != ob) return oa.compareTo(ob);
        return ((b['created_at'] as String?) ?? '')
            .compareTo((a['created_at'] as String?) ?? '');
      }
      if (sortBy == 'due') {
        final da = (a['due_date'] as String?) ?? '9999';
        final db = (b['due_date'] as String?) ?? '9999';
        return da.compareTo(db);
      }
      if (sortBy == 'priority') {
        final sa = a['is_starred'] == true ? 0 : 1;
        final sb = b['is_starred'] == true ? 0 : 1;
        if (sa != sb) return sa.compareTo(sb);
        final pa = prioWeight(a['priority'] as String?);
        final pb = prioWeight(b['priority'] as String?);
        if (pa != pb) return pa.compareTo(pb);
        return ((b['created_at'] as String?) ?? '')
            .compareTo((a['created_at'] as String?) ?? '');
      }
      if (sortBy == 'starred') {
        final sa = a['is_starred'] == true ? 0 : 1;
        final sb = b['is_starred'] == true ? 0 : 1;
        return sa.compareTo(sb);
      }
      return ((b['created_at'] as String?) ?? '')
          .compareTo((a['created_at'] as String?) ?? '');
    });

    return filtered;
  }

  Widget _buildSidebar({bool closeDrawerOnTap = false}) {
    final cs = Theme.of(context).colorScheme;
    final isDesktop = MediaQuery.of(context).size.width >= 920;

    final orderedSidebarLists = <JsonRow>[];
    for (final folderName in appSettings.personalFolders) {
      orderedSidebarLists.addAll(
          lists.where((l) => appSettings.listToFolder[l['id']] == folderName));
    }
    final uncategorizedLists = lists
        .where((l) => !appSettings.personalFolders
            .contains(appSettings.listToFolder[l['id']]))
        .toList();
    orderedSidebarLists.addAll(uncategorizedLists);

    Widget buildListRow(JsonRow list) {
      final lid = list['id'] as String;
      final listIdx = orderedSidebarLists.indexWhere((l) => l['id'] == lid);
      final isSel = !listSelectionMode && selectedListId == lid;
      final isChecked = listSelectionMode && selectedListIds.contains(lid);
      final openInList = (selectedListId == lid && !loadingTasks)
          ? _currentTasks.where((t) => t['is_completed'] != true).length
          : (_listOpenCounts[lid] ?? 0);
      final customColorVal = appSettings.listColors[lid];
      final iconColor =
          customColorVal != null ? Color(customColorVal) : cs.primary;

      final tileContent = DragTarget<_TaskDragData>(
        onWillAcceptWithDetails: (details) =>
            !listSelectionMode &&
            _canEditList(lid) &&
            details.data.task['list_id'] != lid,
        onAcceptWithDetails: (details) async {
          final task = details.data.task;
          await supabase
              .from('tasks')
              .update({'list_id': lid}).eq('id', task['id']);
          await _refreshTasks();
          _showMsg(tr(
            'کار «${task['title']}» به لیست «${list['title']}» منتقل شد.',
            'Moved "${task['title']}" to "${list['title']}".',
          ));
        },
        builder: (context, candidateData, rejectedData) {
          final isHovering = candidateData.isNotEmpty;
          return GestureDetector(
            onSecondaryTapDown: (d) =>
                _showListContextMenu(d.globalPosition, list),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: isHovering
                    ? cs.primary.withAlpha(45)
                    : (isChecked
                        ? cs.secondaryContainer
                        : (isSel ? cs.primaryContainer : Colors.transparent)),
                borderRadius: BorderRadius.circular(10),
                border: (isHovering || isChecked)
                    ? Border.all(color: cs.primary, width: 1.5)
                    : null,
              ),
              child: ListTile(
                dense: true,
                leading: listSelectionMode
                    ? Checkbox(
                        visualDensity: VisualDensity.compact,
                        value: isChecked,
                        onChanged: (_) => _toggleListSelection(lid,
                            index: listIdx, ordered: orderedSidebarLists),
                      )
                    : Icon(Icons.list_alt_rounded, color: iconColor, size: 20),
                title: Text(
                  list['title'] as String,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSel ? cs.onPrimaryContainer : cs.onSurface,
                    fontWeight: (isSel || isChecked)
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                trailing: listSelectionMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (openInList > 0)
                            Text(
                              toPersianDigits(openInList.toString()),
                              style: TextStyle(
                                  fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                          IconButton(
                            icon: Icon(Icons.more_vert,
                                size: 16, color: cs.onSurfaceVariant),
                            onPressed: () {
                              final box =
                                  context.findRenderObject() as RenderBox?;
                              final pos = box != null
                                  ? box.localToGlobal(const Offset(120, 260))
                                  : const Offset(120, 260);
                              _showListContextMenu(pos, list);
                            },
                          ),
                        ],
                      ),
                onLongPress: () => _toggleListSelection(lid,
                    index: listIdx, ordered: orderedSidebarLists),
                onTap: () {
                  final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                      HardwareKeyboard.instance.isMetaPressed;
                  final isShift = HardwareKeyboard.instance.isShiftPressed;
                  if (listSelectionMode || isCtrl || isShift) {
                    _toggleListSelection(lid,
                        index: listIdx, ordered: orderedSidebarLists);
                    return;
                  }
                  _selectList(lid);
                  if (closeDrawerOnTap) Navigator.pop(context);
                },
              ),
            ),
          );
        },
      );

      final dragFeedback = Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 220,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: cs.primary),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.folder_copy_outlined, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  list['title'] as String,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: cs.onPrimaryContainer),
                ),
              ),
            ],
          ),
        ),
      );

      // کشیدن و رها کردن لیست به داخل فولدرها (وب و اپ)
      if (!listSelectionMode) {
        if (isDesktop) {
          return Draggable<_ListDragData>(
            data: _ListDragData(list),
            feedback: dragFeedback,
            childWhenDragging: Opacity(opacity: 0.35, child: tileContent),
            child: tileContent,
          );
        }
        return LongPressDraggable<_ListDragData>(
          data: _ListDragData(list),
          feedback: dragFeedback,
          childWhenDragging: Opacity(opacity: 0.35, child: tileContent),
          child: tileContent,
        );
      }
      return tileContent;
    }

    final myUsername =
        (profilesMap[currentUserId]?['username'] ?? '').toString();

    return Container(
      color: cs.surface,
      child: SafeArea(
        child: Column(
          children: [
            InkWell(
              onTap: () {
                showDialog(
                  context: context,
                  builder: (_) => UserSettingsDialog(
                    profilesMap: profilesMap,
                    onProfileUpdated: _loadInitialData,
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                color: cs.primaryContainer.withAlpha(110),
                child: Row(
                  children: [
                    const HaLogoBadge(size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentUserName,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            myUsername.isNotEmpty
                                ? '@$myUsername'
                                : currentUserEmail,
                            style: TextStyle(
                                fontSize: 11, color: cs.onSurfaceVariant),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.settings_outlined,
                        size: 20, color: cs.onSurfaceVariant),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            _smartTile(
              icon: Icons.inbox_rounded,
              color: cs.primary,
              title: tr('همه کارها', 'All Tasks'),
              count: _countAllOpen,
              selected: selectedListId == null && smartFilter == 'all',
              onTap: () {
                _selectList(null, filter: 'all');
                if (closeDrawerOnTap) Navigator.pop(context);
              },
            ),
            _smartTile(
              icon: Icons.star_rounded,
              color: Colors.amber.shade700,
              title: tr('ستاره‌دارها', 'Starred'),
              count: _countStarred,
              selected: selectedListId == null && smartFilter == 'starred',
              onTap: () {
                _selectList(null, filter: 'starred');
                if (closeDrawerOnTap) Navigator.pop(context);
              },
            ),
            _smartTile(
              icon: Icons.wb_sunny_outlined,
              color: Colors.orange,
              title: tr('سررسید امروز', 'Due Today'),
              count: _countToday,
              selected: selectedListId == null && smartFilter == 'today',
              onTap: () {
                _selectList(null, filter: 'today');
                if (closeDrawerOnTap) Navigator.pop(context);
              },
            ),
            _smartTile(
              icon: Icons.event_busy_outlined,
              color: Colors.red,
              title: tr('تاریخ‌گذشته‌ها', 'Overdue'),
              selected: selectedListId == null && smartFilter == 'overdue',
              onTap: () {
                _selectList(null, filter: 'overdue');
                if (closeDrawerOnTap) Navigator.pop(context);
              },
            ),
            _smartTile(
              icon: Icons.assignment_ind_outlined,
              color: Colors.indigo,
              title: tr('واگذارشده به من', 'Assigned to Me'),
              count: _countAssigned,
              selected: selectedListId == null && smartFilter == 'assigned',
              onTap: () {
                _selectList(null, filter: 'assigned');
                if (closeDrawerOnTap) Navigator.pop(context);
              },
            ),
            _smartTile(
              icon: Icons.calendar_month_outlined,
              color: Colors.teal,
              title: tr('برنامه‌ریزی‌شده‌ها', 'Planned'),
              selected: selectedListId == null && smartFilter == 'planned',
              onTap: () {
                _selectList(null, filter: 'planned');
                if (closeDrawerOnTap) Navigator.pop(context);
              },
            ),
            const Divider(height: 12),
            // نوار مدیریت لیست‌ها (رها کردن لیست اینجا آن را از فولدر خارج می‌کند)
            DragTarget<_ListDragData>(
              onWillAcceptWithDetails: (d) =>
                  appSettings.listToFolder[d.data.list['id']] != null,
              onAcceptWithDetails: (d) async {
                final lid = d.data.list['id'] as String;
                await appSettings.assignListFolder(lid, null);
                _showMsg(tr('لیست از فولدر خارج شد.', 'Removed from folder.'));
              },
              builder: (ctx, cand, _) => Container(
                color: cand.isNotEmpty
                    ? cs.primary.withAlpha(35)
                    : Colors.transparent,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                child: listSelectionMode
                    ? Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: tr('لغو انتخاب', 'Cancel'),
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: _exitListSelectionMode,
                          ),
                          Expanded(
                            child: Text(
                              '${toPersianDigits(selectedListIds.length.toString())} ${tr('لیست', 'selected')}',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip:
                                tr('انتخاب همه لیست‌ها', 'Select All Lists'),
                            icon:
                                const Icon(Icons.select_all_rounded, size: 18),
                            onPressed: () {
                              setState(() {
                                if (selectedListIds.length == lists.length) {
                                  selectedListIds.clear();
                                  listSelectionMode = false;
                                } else {
                                  selectedListIds.addAll(
                                      lists.map((l) => l['id'] as String));
                                }
                              });
                            },
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: tr('حذف لیست‌های انتخاب‌شده',
                                'Delete Selected Lists'),
                            icon: const Icon(Icons.delete_outline,
                                size: 19, color: Colors.red),
                            onPressed: selectedListIds.isEmpty
                                ? null
                                : () {
                                    final targets = lists
                                        .where((l) =>
                                            selectedListIds.contains(l['id']))
                                        .toList();
                                    _deleteListsFlow(targets);
                                  },
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Text(
                            cand.isNotEmpty
                                ? tr('رها کنید (خروج از فولدر)',
                                    'Drop to remove from folder')
                                : tr('لیست‌ها', 'Lists'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: cand.isNotEmpty
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          if (lists.isNotEmpty)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: tr('انتخاب چندتایی لیست‌ها',
                                  'Select Multiple Lists'),
                              icon: Icon(Icons.checklist_rtl_rounded,
                                  size: 18, color: cs.onSurfaceVariant),
                              onPressed: () =>
                                  setState(() => listSelectionMode = true),
                            ),
                        ],
                      ),
              ),
            ),
            Expanded(
              child: loadingLists
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      children: [
                        ...appSettings.personalFolders.map((folderName) {
                          final folderLists = lists
                              .where((l) =>
                                  appSettings.listToFolder[l['id']] ==
                                  folderName)
                              .toList();
                          return DragTarget<_ListDragData>(
                            onWillAcceptWithDetails: (d) =>
                                appSettings.listToFolder[d.data.list['id']] !=
                                folderName,
                            onAcceptWithDetails: (d) async {
                              final lid = d.data.list['id'] as String;
                              await appSettings.assignListFolder(
                                  lid, folderName);
                              _showMsg(tr(
                                'لیست «${d.data.list['title']}» به فولدر «$folderName» منتقل شد.',
                                'Moved list to "$folderName".',
                              ));
                            },
                            builder: (ctx, cand, _) => Container(
                              decoration: cand.isNotEmpty
                                  ? BoxDecoration(
                                      color: cs.primary.withAlpha(35),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                          color: cs.primary, width: 1.5),
                                    )
                                  : null,
                              child: ExpansionTile(
                                initiallyExpanded: true,
                                leading: Icon(Icons.folder_outlined,
                                    color: cs.primary, size: 20),
                                title: Text(folderName,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold)),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 16),
                                  onPressed: () => appSettings
                                      .removePersonalFolder(folderName),
                                ),
                                children:
                                    folderLists.map(buildListRow).toList(),
                              ),
                            ),
                          );
                        }),
                        ...uncategorizedLists.map(buildListRow),
                      ],
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 10),
                      ),
                      onPressed: _createListDialog,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(
                        tr('لیست جدید', 'New List'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onPressed: () async {
                      final c = TextEditingController();
                      final name = await showDialog<String>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(
                              tr('فولدر شخصی جدید', 'New Personal Folder')),
                          content: TextField(
                            controller: c,
                            autofocus: true,
                            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
                            decoration: InputDecoration(
                              hintText: tr('نام فولدر...', 'Folder name...'),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text(tr('انصراف', 'Cancel')),
                            ),
                            FilledButton(
                              onPressed: () =>
                                  Navigator.pop(ctx, c.text.trim()),
                              child: Text(tr('ساخت', 'Create')),
                            ),
                          ],
                        ),
                      );
                      if (name != null && name.isNotEmpty) {
                        await appSettings.addPersonalFolder(name);
                      }
                    },
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: Text(tr('فولدر', 'Folder')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _smartTile({
    required IconData icon,
    required Color color,
    required String title,
    required bool selected,
    required VoidCallback onTap,
    int? count,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: selected ? cs.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListTile(
        dense: true,
        leading: Icon(icon, color: color, size: 20),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 13,
            color: selected ? cs.onPrimaryContainer : cs.onSurface,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        trailing: (count != null && count > 0)
            ? Text(
                toPersianDigits(count.toString()),
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              )
            : null,
        onTap: onTap,
      ),
    );
  }

  Future<void> _reorderActiveTasks(
      List<JsonRow> activeTasks, int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;
    final reordered = List<JsonRow>.from(activeTasks);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    for (int i = 0; i < reordered.length; i++) {
      reordered[i]['sort_order'] = i;
    }
    setState(() {
      final done =
          _currentTasks.where((t) => t['is_completed'] == true).toList();
      _currentTasks = [...reordered, ...done];
    });
    if (sortBy != 'manual') {
      await appSettings.setSortBy('manual');
    }
    for (int i = 0; i < reordered.length; i++) {
      await supabase
          .from('tasks')
          .update({'sort_order': i}).eq('id', reordered[i]['id']);
    }
  }

  Widget _buildTasksPane(
    bool isDesktop,
    List<JsonRow> filtered,
    Map<String, List<JsonRow>> subtasksByTask,
    List<String> allTags,
  ) {
    final cs = Theme.of(context).colorScheme;
    final remaining = (storageQuotaBytes - totalStorageUsedBytes)
        .clamp(0, storageQuotaBytes);
    final listTitleMap = {
      for (final l in lists) l['id'] as String: l['title'] as String
    };
    final editableLists =
        lists.where((l) => _canEditList(l['id'] as String)).toList();

    final activeTasks =
        filtered.where((t) => t['is_completed'] != true).toList();
    final doneTasks = filtered.where((t) => t['is_completed'] == true).toList();
    final canAddHere = selectedListId == null || _canEditList(selectedListId);
    final currentListObj = selectedListId != null
        ? lists.where((l) => l['id'] == selectedListId).firstOrNull
        : null;

    final allActiveSelected = activeTasks.isNotEmpty &&
        activeTasks.every((t) => selectedTaskIds.contains(t['id']));
    final allDoneSelected = doneTasks.isNotEmpty &&
        doneTasks.every((t) => selectedTaskIds.contains(t['id']));

    final innerContent = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (selectedTaskId != null) {
          setState(() => selectedTaskId = null);
        }
      },
      child: Column(
        children: [
          // هدر پنجره لیست در نسخه وب/دسکتاپ (عنوان نرم‌افزار در نوار بالا ثابت است)
          if (isDesktop)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(
                    bottom:
                        BorderSide(color: cs.outlineVariant.withAlpha(140))),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(14)),
              ),
              child: Row(
                children: [
                  Icon(
                    selectedListId != null
                        ? Icons.list_alt_rounded
                        : Icons.inbox_rounded,
                    color: cs.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _getHeaderTitle(),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (currentListObj != null &&
                      _isOwnerOfList(selectedListId!))
                    IconButton(
                      tooltip: tr('تغییر نام لیست', 'Rename List'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _renameListDialog(currentListObj),
                    ),
                  if (selectedListId != null)
                    TextButton.icon(
                      onPressed: _showMembersDialog,
                      icon: const Icon(Icons.group_add_outlined, size: 18),
                      label: Text(
                        toPersianDigits(currentListMembers.length.toString()),
                      ),
                    ),
                  IconButton(
                    tooltip: tr('انتخاب چندتایی', 'Multi-select'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.checklist_rtl_rounded, size: 20),
                    onPressed: () => setState(() => selectionMode = !selectionMode),
                  ),
                  PopupMenuButton<String>(
                    tooltip: tr('مرتب‌سازی', 'Sort'),
                    icon: const Icon(Icons.sort_rounded, size: 20),
                    onSelected: (v) => appSettings.setSortBy(v),
                    itemBuilder: (_) => [
                      CheckedPopupMenuItem(
                        value: 'manual',
                        checked: sortBy == 'manual',
                        child: Text(tr('ترتیب دستی (درگ)', 'Manual Order')),
                      ),
                      CheckedPopupMenuItem(
                        value: 'created',
                        checked: sortBy == 'created',
                        child: Text(tr('جدیدترین‌ها', 'Newest')),
                      ),
                      CheckedPopupMenuItem(
                        value: 'due',
                        checked: sortBy == 'due',
                        child: Text(tr('تاریخ سررسید', 'Due Date')),
                      ),
                      CheckedPopupMenuItem(
                        value: 'priority',
                        checked: sortBy == 'priority',
                        child: Text(tr('اولویت', 'Priority')),
                      ),
                      CheckedPopupMenuItem(
                        value: 'starred',
                        checked: sortBy == 'starred',
                        child: Text(tr('ستاره‌دارها', 'Starred')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (isStorageLow)
            Container(
              width: double.infinity,
              color: Colors.red.shade700,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        'هشدار کمبود فضا: فقط ${formatBytes(remaining)} باقی مانده است.',
                        'Low storage: ${formatBytes(remaining)} left.',
                      ),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          if (selectedListId == null && smartFilter == 'starred')
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: FilterChip(
                      label: Text(tr('همه لیست‌ها', 'All Lists')),
                      selected: starredListFilterId == null,
                      onSelected: (_) =>
                          setState(() => starredListFilterId = null),
                    ),
                  ),
                  ...lists.map((l) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: FilterChip(
                          label: Text(l['title'] as String),
                          selected: starredListFilterId == l['id'],
                          onSelected: (_) => setState(
                              () => starredListFilterId = l['id'] as String),
                        ),
                      )),
                ],
              ),
            ),
          if (canAddHere)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.add, color: cs.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: quickAddCtrl,
                          onSubmitted: (_) => _addTask(),
                          decoration: InputDecoration(
                            hintText: tr('افزودن کار جدید و فشردن Enter...',
                                'Add a task + Enter...'),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      FilledButton(
                        onPressed: _addTask,
                        child: Text(tr('ثبت', 'Add')),
                      ),
                    ],
                  ),
                  if (selectedListId == null) ...[
                    const Divider(height: 8),
                    Row(
                      children: [
                        Icon(Icons.list_alt_rounded,
                            size: 16, color: cs.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Text(
                          tr('لیست مقصد:', 'List:'),
                          style: TextStyle(
                              fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String?>(
                              isDense: true,
                              isExpanded: true,
                              value: editableLists.any(
                                      (l) => l['id'] == quickAddTargetListId)
                                  ? quickAddTargetListId
                                  : null,
                              items: [
                                DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text(
                                    tr('بدون لیست (همه کارها)',
                                        'No list (All Tasks)'),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                ...editableLists.map(
                                  (l) => DropdownMenuItem<String?>(
                                    value: l['id'] as String,
                                    child: Text(
                                      (l['title'] ?? '').toString(),
                                      style: const TextStyle(fontSize: 12),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (v) =>
                                  setState(() => quickAddTargetListId = v),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          Expanded(
            child: loadingTasks
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          tr('هیچ کاری در این بخش وجود ندارد.',
                              'No tasks here.'),
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 84),
                        children: [
                          if (activeTasks.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
                              child: Row(
                                children: [
                                  Text(
                                    '${tr('تیک‌نخورده‌ها', 'Unchecked')} (${toPersianDigits(activeTasks.length.toString())})',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  const Spacer(),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                    ),
                                    icon: Icon(
                                      allActiveSelected
                                          ? Icons.deselect_rounded
                                          : Icons.select_all_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      allActiveSelected
                                          ? tr('لغو انتخاب', 'Deselect')
                                          : tr('انتخاب همه تیک‌نخورده‌ها',
                                              'Select all unchecked'),
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        if (allActiveSelected) {
                                          for (final t in activeTasks) {
                                            selectedTaskIds.remove(t['id']);
                                          }
                                          if (selectedTaskIds.isEmpty) {
                                            selectionMode = false;
                                          }
                                        } else {
                                          selectionMode = true;
                                          for (final t in activeTasks) {
                                            selectedTaskIds
                                                .add(t['id'] as String);
                                          }
                                        }
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),
                            ReorderableListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              buildDefaultDragHandles: false,
                              itemCount: activeTasks.length,
                              onReorder: (oldIndex, newIndex) =>
                                  _reorderActiveTasks(
                                      activeTasks, oldIndex, newIndex),
                              itemBuilder: (context, index) {
                                final t = activeTasks[index];
                                return KeyedSubtree(
                                  key: ValueKey(t['id']),
                                  child: _taskCard(
                                    t,
                                    isDesktop,
                                    subtasksByTask[t['id']] ?? [],
                                    listTitleMap,
                                    allTags,
                                    reorderIndex: index,
                                    orderedList: activeTasks,
                                  ),
                                );
                              },
                            ),
                          ],
                          if (doneTasks.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 8, horizontal: 4),
                              child: Row(
                                children: [
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => setState(() =>
                                        showCompletedTasks =
                                            !showCompletedTasks),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 4, horizontal: 4),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            showCompletedTasks
                                                ? Icons.expand_less_rounded
                                                : Icons.expand_more_rounded,
                                            size: 20,
                                            color: cs.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '${tr('انجام‌شده‌ها', 'Completed')} (${toPersianDigits(doneTasks.length.toString())})',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.bold,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                    ),
                                    icon: Icon(
                                      allDoneSelected
                                          ? Icons.deselect_rounded
                                          : Icons.select_all_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      allDoneSelected
                                          ? tr('لغو انتخاب', 'Deselect')
                                          : tr('انتخاب همه تیک‌خورده‌ها',
                                              'Select all checked'),
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        if (allDoneSelected) {
                                          for (final t in doneTasks) {
                                            selectedTaskIds.remove(t['id']);
                                          }
                                          if (selectedTaskIds.isEmpty) {
                                            selectionMode = false;
                                          }
                                        } else {
                                          selectionMode = true;
                                          showCompletedTasks = true;
                                          for (final t in doneTasks) {
                                            selectedTaskIds
                                                .add(t['id'] as String);
                                          }
                                        }
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),
                            if (showCompletedTasks)
                              ...doneTasks.asMap().entries.map((e) => _taskCard(
                                    e.value,
                                    isDesktop,
                                    subtasksByTask[e.value['id']] ?? [],
                                    listTitleMap,
                                    allTags,
                                    orderedList: doneTasks,
                                    listIdx: e.key,
                                  )),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );

    if (isDesktop) {
      return Container(
        margin: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cs.outlineVariant.withAlpha(160)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(18),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: innerContent,
      );
    }

    return Container(color: cs.surfaceContainerLow, child: innerContent);
  }

  Widget _taskCard(
    JsonRow task,
    bool isDesktop,
    List<JsonRow> subs,
    Map<String, String> listTitleMap,
    List<String> allTags, {
    int? reorderIndex,
    List<JsonRow>? orderedList,
    int? listIdx,
  }) {
    final cs = Theme.of(context).colorScheme;
    final taskId = task['id'] as String;
    final effectiveIdx = reorderIndex ?? listIdx;
    final isDone = task['is_completed'] == true;
    final isStarred = task['is_starred'] == true;
    final isMultiSelected = selectionMode && selectedTaskIds.contains(taskId);
    final isSelected = isDesktop && !selectionMode && selectedTaskId == taskId;
    final canEdit = _canEditList(task['list_id'] as String?);
    final rawDue = task['due_date'] as String?;
    final dueDt = DateTime.tryParse(rawDue ?? '')?.toLocal();
    final isOverdue = !isDone && dueDt != null && _isOverdue(dueDt);
    final dueDate = formatAppDate(rawDue);
    final prio = (task['priority'] as String?) ?? 'normal';
    final tags = List<String>.from((task['tags'] as List?) ?? []);

    final assigneeNames = <String>{};
    final mainAssigneeId = task['assigned_to'] as String?;
    if (mainAssigneeId != null && profilesMap[mainAssigneeId] != null) {
      assigneeNames
          .add((profilesMap[mainAssigneeId]!['full_name'] ?? '').toString());
    }
    for (final s in subs) {
      final uid = s['assigned_to'] as String?;
      if (uid != null && profilesMap[uid] != null) {
        assigneeNames.add((profilesMap[uid]!['full_name'] ?? '').toString());
      }
    }
    final assigneesLabel =
        assigneeNames.where((e) => e.isNotEmpty).join('، ');

    final doneSubs = subs.where((s) => s['is_completed'] == true).length;
    final progress = subs.isEmpty ? 0.0 : (doneSubs / subs.length);
    final listName = listTitleMap[task['list_id']] ?? '';

    Color prioColor = Colors.transparent;
    if (isOverdue) {
      prioColor = Colors.red.shade600;
    } else if (prio == 'urgent') {
      prioColor = Colors.red;
    } else if (prio == 'medium') {
      prioColor = Colors.orange;
    }

    final cardColor = isMultiSelected
        ? cs.secondaryContainer
        : (isSelected
            ? cs.primaryContainer.withAlpha(130)
            : (isOverdue
                ? Colors.red.withAlpha(24)
                : (isDone ? cs.surface.withAlpha(170) : cs.surface)));

    final cardWidget = GestureDetector(
      onSecondaryTapDown: (d) => _showTaskContextMenu(d.globalPosition, task),
      child: Card(
        elevation: (isSelected || isMultiSelected) ? 3 : 0.8,
        color: cardColor,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: (isSelected || isMultiSelected)
              ? BorderSide(color: cs.primary, width: 1.6)
              : (prioColor != Colors.transparent
                  ? BorderSide(
                      color: prioColor.withAlpha(isOverdue ? 220 : 160),
                      width: isOverdue ? 1.5 : 1.2)
                  : BorderSide.none),
        ),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          horizontalTitleGap: 6,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (reorderIndex != null && !selectionMode)
                ReorderableDragStartListener(
                  index: reorderIndex,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Icon(Icons.drag_indicator_rounded,
                        size: 19, color: cs.onSurfaceVariant.withAlpha(170)),
                  ),
                ),
              if (selectionMode)
                Checkbox(
                  visualDensity: VisualDensity.compact,
                  value: isMultiSelected,
                  onChanged: (_) => _toggleTaskSelection(taskId,
                      index: effectiveIdx, ordered: orderedList),
                )
              else
                Checkbox(
                  visualDensity: VisualDensity.compact,
                  value: isDone,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4)),
                  onChanged: canEdit
                      ? (val) async {
                          final checked = val ?? false;
                          final nowIso =
                              DateTime.now().toUtc().toIso8601String();
                          if (!checked) {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(tr('بازگشایی کار', 'Reopen Task')),
                                content: Text(
                                  tr(
                                    'با برداشتن تیک، امکان ویرایش مجدد این کار فعال می‌شود و زمان بازگشایی و تغییرات بعدی در سابقه ثبت خواهد شد. ادامه می‌دهید؟',
                                    'Reopen this task? Editing will be re-enabled and logged.',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: Text(tr('انصراف', 'Cancel'))),
                                  FilledButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: Text(tr('بازگشایی', 'Reopen'))),
                                ],
                              ),
                            );
                            if (ok != true) return;
                            await supabase.from('tasks').update({
                              'is_completed': false,
                              'reopened_at': nowIso,
                            }).eq('id', taskId);
                            await supabase
                                .from('subtasks')
                                .update({'is_locked': false})
                                .eq('task_id', taskId);
                            await supabase
                                .from('comments')
                                .update({'is_locked': false})
                                .eq('task_id', taskId);
                            await supabase
                                .from('note_history')
                                .update({'is_locked': false})
                                .eq('task_id', taskId);
                            await logActivity(taskId, currentUserName,
                                'تیک کار را برداشت (بازگشایی مجدد)');
                          } else {
                            await playTickSound();
                            await supabase.from('tasks').update({
                              'is_completed': true,
                              'completed_at': nowIso,
                              'completed_by': currentUserId,
                              'completed_by_name': currentUserName,
                            }).eq('id', taskId);
                            await logActivity(taskId, currentUserName,
                                'کار را تیک زد (انجام شد)');
                          }
                          unawaited(_refreshCounts());
                        }
                      : null,
                ),
            ],
          ),
          title: Text(
            task['title'] as String,
            style: TextStyle(
              fontSize: 14,
              decoration: isDone ? TextDecoration.lineThrough : null,
              color: isOverdue
                  ? Colors.red.shade900
                  : (isDone ? cs.onSurfaceVariant : cs.onSurface),
              fontWeight: isOverdue ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subs.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          backgroundColor: cs.surfaceContainerHighest,
                          valueColor: const AlwaysStoppedAnimation(
                              Color(0xFF16A34A)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${toPersianDigits((progress * 100).round().toString())}٪',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF16A34A),
                      ),
                    ),
                  ],
                ),
              ],
              if ((selectedListId == null && listName.isNotEmpty) ||
                  assigneesLabel.isNotEmpty ||
                  dueDate.isNotEmpty ||
                  tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (selectedListId == null && listName.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.list_alt_rounded,
                                  size: 11, color: cs.onSurfaceVariant),
                              const SizedBox(width: 3),
                              Text(
                                listName,
                                style: TextStyle(
                                    fontSize: 10, color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      if (dueDate.isNotEmpty)
                        Container(
                          padding: isOverdue
                              ? const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2)
                              : EdgeInsets.zero,
                          decoration: isOverdue
                              ? BoxDecoration(
                                  color: Colors.red.shade600,
                                  borderRadius: BorderRadius.circular(6),
                                )
                              : null,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isOverdue
                                    ? Icons.warning_amber_rounded
                                    : Icons.calendar_today,
                                size: 12,
                                color: isOverdue
                                    ? Colors.white
                                    : cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                isOverdue
                                    ? '${tr('تاریخ‌گذشته:', 'Overdue:')} $dueDate'
                                    : dueDate,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isOverdue
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isOverdue ? Colors.white : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (assigneesLabel.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.person_outline,
                                size: 13, color: cs.primary),
                            const SizedBox(width: 2),
                            Text(assigneesLabel,
                                style: const TextStyle(fontSize: 11)),
                          ],
                        ),
                      ...tags.map((tg) => Text(
                            '#$tg',
                            style: TextStyle(
                                fontSize: 11,
                                color: cs.primary,
                                fontWeight: FontWeight.w500),
                          )),
                    ],
                  ),
                ),
            ],
          ),
          trailing: selectionMode
              ? null
              : IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(
                    isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                    color: isStarred ? Colors.amber.shade700 : Colors.grey,
                  ),
                  onPressed: canEdit
                      ? () async {
                          await supabase
                              .from('tasks')
                              .update({'is_starred': !isStarred})
                              .eq('id', taskId);
                          unawaited(_refreshCounts());
                        }
                      : null,
                ),
          onLongPress: isDesktop
              ? null
              : () => _toggleTaskSelection(taskId,
                  index: effectiveIdx, ordered: orderedList),
          onTap: () {
            final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                HardwareKeyboard.instance.isMetaPressed;
            final isShift = HardwareKeyboard.instance.isShiftPressed;
            if (selectionMode || isCtrl || isShift) {
              _toggleTaskSelection(taskId,
                  index: effectiveIdx, ordered: orderedList);
              return;
            }
            _openTaskById(taskId, allTags);
          },
        ),
      ),
    );

    // استفاده از LongPressDraggable روی دسکتاپ برای انتقال به لیست دیگر تا با دستگیره درگ بالا/پایین تداخل نکند
    if (isDesktop && !selectionMode && canEdit) {
      return LongPressDraggable<_TaskDragData>(
        data: _TaskDragData(task),
        feedback: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 280,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.primary),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.drive_file_move_outline,
                    size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    task['title'] as String,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: cardWidget),
        child: cardWidget,
      );
    }

    return cardWidget;
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 920;
    final cs = Theme.of(context).colorScheme;

    final filteredTasks = _getFilteredTasks();
    final allTags = _currentTasks
        .expand((t) => List<String>.from((t['tags'] as List?) ?? []))
        .toSet()
        .toList();

    final subtasksByTask = <String, List<JsonRow>>{};
    for (final s in _currentSubtasks) {
      final tid = s['task_id'] as String;
      subtasksByTask.putIfAbsent(tid, () => []).add(s);
    }

    final selectedTaskListId = selectedTaskId != null
        ? _currentTasks
            .where((t) => t['id'] == selectedTaskId)
            .map((t) => t['list_id'] as String?)
            .firstOrNull
        : null;

    final currentListObj = selectedListId != null
        ? lists.where((l) => l['id'] == selectedListId).firstOrNull
        : null;

    return Scaffold(
      appBar: selectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _exitSelectionMode,
              ),
              title: Text(
                '${toPersianDigits(selectedTaskIds.length.toString())} ${tr('انتخاب‌شده', 'selected')}',
              ),
              actions: [
                IconButton(
                  tooltip: tr('انتخاب همه', 'Select All'),
                  icon: const Icon(Icons.select_all_rounded),
                  onPressed: () {
                    setState(() {
                      if (selectedTaskIds.length == filteredTasks.length) {
                        selectedTaskIds.clear();
                        selectionMode = false;
                      } else {
                        selectedTaskIds.addAll(
                            filteredTasks.map((t) => t['id'] as String));
                      }
                    });
                  },
                ),
                IconButton(
                  tooltip: tr('انتقال گروهی', 'Move Selected'),
                  icon: const Icon(Icons.drive_file_move_outline),
                  onPressed: _bulkMoveTasks,
                ),
                IconButton(
                  tooltip: tr('حذف گروهی', 'Delete Selected'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _bulkDeleteTasks,
                ),
              ],
            )
          : AppBar(
              titleSpacing: isDesktop ? 16 : 4,
              title: showSearch
                  ? TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      style: TextStyle(color: cs.onPrimary),
                      decoration: InputDecoration(
                        hintText: tr(
                            'جستجو در کارها، یادداشت‌ها و تگ‌ها...', 'Search...'),
                        hintStyle: TextStyle(color: cs.onPrimary.withAlpha(180)),
                        border: InputBorder.none,
                      ),
                      onChanged: (v) => setState(() => searchQuery = v),
                    )
                  : (isDesktop
                      ? const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            HaLogoBadge(size: 30),
                            SizedBox(width: 10),
                            Text(
                              'H.A. Tasks',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 18),
                            ),
                          ],
                        )
                      : Text(
                          _getHeaderTitle(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16),
                        )),
              actions: [
                if (showSearch)
                  IconButton(
                    tooltip: tr('بستن جستجو', 'Close search'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      setState(() {
                        showSearch = false;
                        searchCtrl.clear();
                        searchQuery = '';
                      });
                    },
                  )
                else if (isDesktop) ...[
                  IconButton(
                    tooltip: tr('جستجو', 'Search'),
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => setState(() => showSearch = true),
                  ),
                  StreamBuilder<List<JsonRow>>(
                    stream: _notificationsStream,
                    builder: (ctx, nSnap) {
                      final unread = (nSnap.data ?? [])
                          .where((n) => n['is_read'] != true)
                          .length;
                      return IconButton(
                        tooltip: tr('اعلان‌ها', 'Notifications'),
                        onPressed: () => _showNotificationsDialog(allTags),
                        icon: Badge(
                          isLabelVisible: unread > 0,
                          label: Text(toPersianDigits(unread.toString())),
                          child: const Icon(Icons.notifications_outlined),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                ] else ...[
                  StreamBuilder<List<JsonRow>>(
                    stream: _notificationsStream,
                    builder: (ctx, nSnap) {
                      final unread = (nSnap.data ?? [])
                          .where((n) => n['is_read'] != true)
                          .length;
                      return IconButton(
                        tooltip: tr('اعلان‌ها', 'Notifications'),
                        onPressed: () => _showNotificationsDialog(allTags),
                        icon: Badge(
                          isLabelVisible: unread > 0,
                          label: Text(toPersianDigits(unread.toString())),
                          child: const Icon(Icons.notifications_outlined),
                        ),
                      );
                    },
                  ),
                  PopupMenuButton<String>(
                    tooltip: tr('گزینه‌های بیشتر', 'More options'),
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (action) {
                      if (action == 'search') {
                        setState(() => showSearch = true);
                      } else if (action == 'rename' && currentListObj != null) {
                        _renameListDialog(currentListObj);
                      } else if (action == 'members') {
                        _showMembersDialog();
                      } else if (action == 'select') {
                        setState(() => selectionMode = true);
                      } else if (action == 'sort') {
                        showModalBottomSheet(
                          context: context,
                          builder: (sheetCtx) => SafeArea(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 14, 16, 6),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.sort_rounded, size: 20),
                                      const SizedBox(width: 8),
                                      Text(
                                        tr('مرتب‌سازی کارها', 'Sort Tasks'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(),
                                ...[
                                  (
                                    'manual',
                                    tr('ترتیب دستی (درگ)', 'Manual Order')
                                  ),
                                  ('created', tr('جدیدترین‌ها', 'Newest')),
                                  ('due', tr('تاریخ سررسید', 'Due Date')),
                                  ('priority', tr('اولویت', 'Priority')),
                                  ('starred', tr('ستاره‌دارها', 'Starred')),
                                ].map(
                                  (opt) => ListTile(
                                    dense: true,
                                    title: Text(opt.$2),
                                    trailing: sortBy == opt.$1
                                        ? Icon(Icons.check_rounded,
                                            color: cs.primary)
                                        : null,
                                    onTap: () {
                                      appSettings.setSortBy(opt.$1);
                                      Navigator.pop(sheetCtx);
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'search',
                        child: Row(
                          children: [
                            const Icon(Icons.search_rounded, size: 20),
                            const SizedBox(width: 10),
                            Text(tr('جستجو', 'Search')),
                          ],
                        ),
                      ),
                      if (currentListObj != null &&
                          _isOwnerOfList(selectedListId!))
                        PopupMenuItem(
                          value: 'rename
