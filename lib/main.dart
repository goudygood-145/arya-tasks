import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core.dart';
import 'home_screen.dart';
import 'env_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    await BrowserContextMenu.disableContextMenu();
  }
  await appSettings.load();
  await Supabase.initialize(
    url: EnvConfig.supabaseUrl,
    anonKey: EnvConfig.supabaseAnonKey.isNotEmpty
        ? EnvConfig.supabaseAnonKey
        : 'کلید_فعلی_سوپابیس_خودتان_را_اینجا_نگه_دارید',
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
        final isFa = appSettings.lang == 'fa';
        return MaterialApp(
          title: 'H.A. Tasks',
          debugShowCheckedModeBanner: false,
          locale: isFa ? const Locale('fa', 'IR') : const Locale('en', 'US'),
          supportedLocales: const [
            Locale('fa', 'IR'),
            Locale('en', 'US'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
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
                      style:
                          TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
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
                            : Text(
                                tr('ذخیره رمز جدید و ورود', 'Save Password')),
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
                          'لینک تغییر رمز به ایمیل «$mail» ارسال شد.',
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
                  'لینک تأیید به ایمیل «$email» ارسال شد. لطفاً صندوق ورودی یا پوشه Spam را بررسی کنید.',
                  'A verification link was sent to $email.',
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
                                  : tr('ثبت‌نام', 'Sign Up')),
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
