import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core.dart';
import 'settings_and_tools.dart';
import 'task_detail.dart';
import 'tickets_screen.dart';
import 'updater_stub.dart' if (dart.library.io) 'updater_android.dart';
import 'fcm_stub.dart' if (dart.library.io) 'fcm_android.dart';
import 'web_utils_stub.dart'
    if (dart.library.js_interop) 'web_utils_web.dart';

part 'home_ui.dart';

const int _currentAppBuild =
    int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 0);
const String _currentUpdateNotesB64 =
    String.fromEnvironment('APP_UPDATE_NOTES_B64', defaultValue: '');

String get _currentUpdateNotes {
  if (_currentUpdateNotesB64.isEmpty) return '';
  try {
    return utf8.decode(base64Decode(_currentUpdateNotesB64));
  } catch (_) {
    return '';
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  List<JsonRow> lists = [];
  List<JsonRow> _visibleTasks = [];
  List<JsonRow> _visibleSubtasks = [];
  Map<String, JsonRow> profilesMap = {};
  Map<String, String> myListRoles = {};
  List<JsonRow> currentListMembers = [];

  // شمارنده‌های دقیق مستقیم از دیتابیس
  Map<String, int> _listOpenCounts = {};
  int _countAllOpen = 0;
  int _countStarred = 0;
  int _countToday = 0;
  int _countOverdue = 0;
  int _countAssigned = 0;

  // مدیریت اعلان‌ها (کارکرد حتی بدون WebSocket در وب)
  int _unreadNotifCount = 0;
  final Set<String> _handledNotifIds = {};
  bool _initialNotifsCaptured = false;
  Timer? _notifPollTimer;
  Timer? _webVersionTimer;
  bool _webUpdateDialogOpen = false;
  bool _webUpdateDismissedThisSession = false;
  DateTime _lastCheckedDay = DateTime.now();

  String? selectedListId;
  String? quickAddTargetListId;
  String smartFilter = 'all';
  String? starredListFilterId;
  String? overdueListFilterId;
  bool overdueNewestFirst = true;
  String? selectedTaskId;
  String searchQuery = '';
  bool isSearching = false;
  String get sortBy => appSettings.sortBy;

  // انتخاب چندتایی کارها و لیست‌ها (پشتیبانی از Ctrl و Shift)
  bool selectionMode = false;
  final Set<String> selectedTaskIds = {};
  int? _lastTaskSelectIndex;

  bool listSelectionMode = false;
  final Set<String> selectedListIds = {};
  int? _lastListSelectIndex;

  bool loadingLists = true;
  bool loadingTasks = false;
  bool _restoredLastList = false;
  bool showCompletedTasks = false;
  int totalStorageUsedBytes = 0;

  final quickAddCtrl = TextEditingController();
  final searchCtrl = TextEditingController();
  bool isEditingListTitle = false;
  final listTitleEditCtrl = TextEditingController();
  StreamSubscription? _sessionSub;
  RealtimeChannel? _realtimeChannel;
  OverlayEntry? _topNotifOverlay;

  String get currentUserId => supabase.auth.currentUser!.id;
  String get currentUserEmail => supabase.auth.currentUser?.email ?? '';
  String get currentUserName =>
      (profilesMap[currentUserId]?['full_name'] as String?) ?? currentUserEmail;
  bool get isSuperAdmin => profilesMap[currentUserId]?['is_super_admin'] == true;
  bool get isSupportAgent =>
      profilesMap[currentUserId]?['is_support_agent'] == true;
  bool get isTicketStaff => isSuperAdmin || isSupportAgent;
  String get currentUserShortId =>
      (profilesMap[currentUserId]?['short_id'] ?? '').toString();
  bool get isStorageLow =>
      (storageQuotaBytes - totalStorageUsedBytes) <= lowStorageThresholdBytes;

  void _updateState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appSettings.addListener(_onSettingsChanged);
    _setupRealtimeSync();
    _initSessionWatch();
    _loadInitialData();
    _refreshStorage();
    _checkAndroidPermissions();
    _startNotificationPolling();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (kIsWeb && appSettings.webNotifEnabled) {
        requestWebNotificationPermission();
      }
      checkForAndroidUpdate(context);
      _checkWhatsNewAndWebUpdate();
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
      unawaited(_pollNotifications());
    }
  }

  @override
  void dispose() {
    _notifPollTimer?.cancel();
    _webVersionTimer?.cancel();
    _topNotifOverlay?.remove();
    _topNotifOverlay = null;
    WidgetsBinding.instance.removeObserver(this);
    appSettings.removeListener(_onSettingsChanged);
    _sessionSub?.cancel();
    if (_realtimeChannel != null) {
      supabase.removeChannel(_realtimeChannel!);
    }
    quickAddCtrl.dispose();
    searchCtrl.dispose();
    listTitleEditCtrl.dispose();
    super.dispose();
  }

  // بررسی دوره‌ای اعلان‌ها و تغییر روز (برای بروزرسانی خودکار سررسید امروز و تاریخ‌گذشته‌ها)
  void _startNotificationPolling() {
    unawaited(_pollNotifications());
    _notifPollTimer?.cancel();
    _notifPollTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      unawaited(_pollNotifications());
      final now = DateTime.now();
      if (now.day != _lastCheckedDay.day ||
          now.month != _lastCheckedDay.month ||
          now.year != _lastCheckedDay.year) {
        _lastCheckedDay = now;
        unawaited(_refreshTasks());
      }
    });
    if (kIsWeb) {
      _webVersionTimer?.cancel();
      _webVersionTimer = Timer.periodic(const Duration(seconds: 60), (_) {
        unawaited(_checkRemoteWebVersion());
      });
    }
  }

  Future<void> _pollNotifications() async {
    if (!mounted) return;
    try {
      final rows = await supabase
          .from('notifications')
          .select()
          .eq('user_id', currentUserId)
          .order('created_at', ascending: false)
          .limit(30);
      final list = List<JsonRow>.from(rows);
      final unreadCount = list.where((n) => n['is_read'] != true).length;

      if (mounted && unreadCount != _unreadNotifCount) {
        setState(() => _unreadNotifCount = unreadCount);
      }

      if (!_initialNotifsCaptured) {
        _initialNotifsCaptured = true;
        for (final n in list) {
          final id = n['id']?.toString();
          if (id != null) _handledNotifIds.add(id);
        }
        return;
      }

      final newUnread = list
          .where((n) =>
              n['is_read'] != true &&
              n['id'] != null &&
              !_handledNotifIds.contains(n['id'].toString()))
          .toList()
          .reversed;

      for (final n in newUnread) {
        await _onIncomingNotification(n);
      }
    } catch (_) {}
  }

  Future<void> _navigateToNotificationTarget(String? lid, String? tid) async {
    await _loadInitialData(silent: true);
    if (!mounted) return;
    final allTags = _visibleTasks
        .expand((t) => List<String>.from((t['tags'] as List?) ?? []))
        .toSet()
        .toList();
    if (lid != null && lists.any((l) => l['id'] == lid)) {
      _selectList(lid);
    }
    if (tid != null) {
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
    if (kIsWeb && !appSettings.webNotifEnabled) return;

    _topNotifOverlay?.remove();
    final cs = Theme.of(context).colorScheme;
    final isBottom = kIsWeb && appSettings.webNotifVertical == 'bottom';
    final isRight = kIsWeb && appSettings.webNotifHorizontal == 'right';

    final bannerCard = Material(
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
            unawaited(_pollNotifications());
          }
          await _navigateToNotificationTarget(listId, taskId);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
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
                      unawaited(_pollNotifications());
                    }
                    await _navigateToNotificationTarget(listId, taskId);
                  },
                  child: Text(
                    tr('مشاهده', 'View'),
                    style: TextStyle(
                        color: cs.inversePrimary, fontWeight: FontWeight.bold),
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon:
                    Icon(Icons.close, size: 18, color: cs.onInverseSurface),
                onPressed: () {
                  _topNotifOverlay?.remove();
                  _topNotifOverlay = null;
                },
              ),
            ],
          ),
        ),
      ),
    );

    final entry = OverlayEntry(
      builder: (ctx) => Positioned(
        top: isBottom
            ? null
            : (kIsWeb ? 16 : MediaQuery.of(ctx).padding.top + 12),
        bottom: isBottom ? 18 : null,
        left: kIsWeb ? (isRight ? null : 16) : 14,
        right: kIsWeb ? (isRight ? 16 : null) : 14,
        child: kIsWeb
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: bannerCard,
              )
            : bannerCard,
      ),
    );
    _topNotifOverlay = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
    Future.delayed(const Duration(seconds: 7), () {
      if (_topNotifOverlay == entry) {
        entry.remove();
        _topNotifOverlay = null;
      }
    });
  }

  Future<bool> _isWebUpdateSnoozed() async {
    if (_webUpdateDismissedThisSession || _webUpdateDialogOpen) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final snoozeUntil = prefs.getInt('web_update_snooze_until') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch < snoozeUntil) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _checkRemoteWebVersion() async {
    if (!kIsWeb || _currentAppBuild <= 0) return;
    if (await _isWebUpdateSnoozed()) return;
    try {
      final bytes = await supabase.storage
          .from('app-releases')
          .download('web_version.json');
      final info = jsonDecode(utf8.decode(bytes));
      final remoteBuild = (info['build'] as num?)?.toInt() ?? 0;
      final remoteNotes = (info['notes'] ?? '').toString().trim();
      if (remoteBuild > _currentAppBuild && mounted) {
        await _showWebUpdateDialog(
          tr('نسخه جدید H.A. Tasks آماده است', 'New H.A. Tasks Update Ready'),
          remoteNotes,
        );
      }
    } catch (_) {}
  }

  Future<void> _checkWhatsNewAndWebUpdate() async {
    if (_currentAppBuild <= 0) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSeen = prefs.getInt('last_seen_app_build');

      if (lastSeen != null &&
          _currentAppBuild > lastSeen &&
          _currentUpdateNotes.trim().isNotEmpty &&
          mounted) {
        await prefs.remove('web_update_snooze_until');
        await showDialog(
          context: context,
          useRootNavigator: true,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.auto_awesome_rounded,
                    color: Color(0xFF16A34A)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('تغییرات نسخه جدید', 'What\'s New'),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Text(
                _currentUpdateNotes.trim(),
                style: const TextStyle(fontSize: 13.5, height: 1.6),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('عالیه، متوجه شدم', 'Got it')),
              ),
            ],
          ),
        );
      }
      await prefs.setInt('last_seen_app_build', _currentAppBuild);

      if (kIsWeb) {
        await _checkRemoteWebVersion();
      }
    } catch (_) {}
  }

  Future<void> _showWebUpdateDialog(String title, String notes) async {
    if (!mounted || _webUpdateDialogOpen) return;
    _webUpdateDialogOpen = true;
    try {
      await showDialog(
        context: context,
        useRootNavigator: true,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.system_update_alt_rounded,
                  color: Color(0xFF16A34A)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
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
                      'نسخه جدید با بهبودها و امکانات تازه آماده است. می‌توانید همین الان به‌روزرسانی کنید یا بعداً انجام دهید.',
                      'A new version with improvements is ready. You can update now or later.',
                    ),
                    style: const TextStyle(fontSize: 12.5, height: 1.55),
                  ),
                  if (notes.trim().isNotEmpty) ...[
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
                        notes.trim(),
                        style: const TextStyle(fontSize: 12.5, height: 1.6),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                _webUpdateDismissedThisSession = true;
                try {
                  final prefs = await SharedPreferences.getInstance();
                  final snoozeUntil = DateTime.now()
                      .add(const Duration(hours: 4))
                      .millisecondsSinceEpoch;
                  await prefs.setInt('web_update_snooze_until', snoozeUntil);
                } catch (_) {}
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(tr('بعداً', 'Later')),
            ),
            FilledButton.icon(
              onPressed: () async {
                try {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.remove('web_update_snooze_until');
                } catch (_) {}
                if (ctx.mounted) Navigator.pop(ctx);
                reloadWebPage();
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(tr('به‌روزرسانی الان', 'Update Now')),
            ),
          ],
        ),
      );
    } finally {
      _webUpdateDialogOpen = false;
    }
  }

  Future<void> _onIncomingNotification(JsonRow notif) async {
    if (notif['user_id'] != currentUserId) return;
    final nid = notif['id']?.toString();
    if (nid != null) {
      if (_handledNotifIds.contains(nid)) return;
      _handledNotifIds.add(nid);
    }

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

    if (isAppUpdate) {
      if (notif['id'] != null) {
        await supabase
            .from('notifications')
            .update({'is_read': true}).eq('id', notif['id']);
      }
      unawaited(_pollNotifications());
      if (!mounted) return;
      if (kIsWeb) {
        if (!await _isWebUpdateSnoozed()) {
          await _showWebUpdateDialog(
            tr('نسخه جدید H.A. Tasks آماده است', 'New H.A. Tasks Update Ready'),
            body,
          );
        }
      } else {
        await checkForAndroidUpdate(context);
      }
      return;
    }

    unawaited(_refreshTasks());
    unawaited(_pollNotifications());
    if (!mounted) return;

    if (kIsWeb) {
      if (appSettings.webNotifEnabled) {
        showWebBrowserNotification(title, body);
        _showTopNotificationBanner(
          title: title,
          body: body,
          notifId: nid,
          listId: notif['list_id'] as String?,
          taskId: notif['task_id'] as String?,
        );
      }
    } else {
      _showTopNotificationBanner(
        title: title,
        body: body,
        notifId: nid,
        listId: notif['list_id'] as String?,
        taskId: notif['task_id'] as String?,
      );
    }
  }

  void _setupRealtimeSync() {
    _realtimeChannel = supabase.channel('ha_tasks_live_sync')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'notifications',
        callback: (payload) {
          final rec = JsonRow.from(payload.newRecord);
          _onIncomingNotification(rec);
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'notifications',
        callback: (payload) {
          final rec = JsonRow.from(payload.newRecord);
          if (rec['user_id'] == currentUserId) {
            if (rec['is_read'] == true) {
              _topNotifOverlay?.remove();
              _topNotifOverlay = null;
            }
            unawaited(_pollNotifications());
          }
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.delete,
        schema: 'public',
        table: 'notifications',
        callback: (_) => unawaited(_pollNotifications()),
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
      final now = DateTime.now();
      final todayStartUtc =
          DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
      final tomorrowStartUtc = DateTime(now.year, now.month, now.day + 1)
          .toUtc()
          .toIso8601String();
      final res = await supabase.rpc('get_task_counts', params: {
        'p_today_start': todayStartUtc,
        'p_tomorrow_start': tomorrowStartUtc,
      });
      if (res is Map && mounted) {
        final byListRaw = res['by_list'] is Map ? (res['by_list'] as Map) : {};
        final map = <String, int>{};
        byListRaw.forEach((k, v) {
          map[k.toString()] = (v as num?)?.toInt() ?? 0;
        });
        setState(() {
          _listOpenCounts = map;
          _countAllOpen = (res['all'] as num?)?.toInt() ?? 0;
          _countStarred = (res['starred'] as num?)?.toInt() ?? 0;
          _countToday = (res['today'] as num?)?.toInt() ?? 0;
          _countOverdue = (res['overdue'] as num?)?.toInt() ?? 0;
          _countAssigned = (res['assigned'] as num?)?.toInt() ?? 0;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadVisibleTasks({bool silent = false}) async {
    if (!silent && mounted) setState(() => loadingTasks = true);
    try {
      List data;
      final now = DateTime.now();
      final todayStartUtc =
          DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
      final tomorrowStartUtc = DateTime(now.year, now.month, now.day + 1)
          .toUtc()
          .toIso8601String();

      if (selectedListId != null) {
        data = await supabase
            .from('tasks')
            .select()
            .eq('list_id', selectedListId!)
            .isFilter('deleted_at', null)
            .order('sort_order', ascending: true)
            .order('created_at', ascending: false);
      } else if (smartFilter == 'starred') {
        data = await supabase
            .from('tasks')
            .select()
            .eq('is_starred', true)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false);
      } else if (smartFilter == 'today') {
        data = await supabase
            .from('tasks')
            .select()
            .isFilter('deleted_at', null)
            .gte('due_date', todayStartUtc)
            .lt('due_date', tomorrowStartUtc)
            .order('created_at', ascending: false);
      } else if (smartFilter == 'overdue') {
        data = await supabase
            .from('tasks')
            .select()
            .isFilter('deleted_at', null)
            .eq('is_completed', false)
            .lt('due_date', todayStartUtc)
            .order('due_date', ascending: false);
      } else if (smartFilter == 'planned') {
        data = await supabase
            .from('tasks')
            .select()
            .isFilter('deleted_at', null)
            .not('due_date', 'is', null)
            .order('due_date', ascending: true);
      } else if (smartFilter == 'assigned') {
        final mySubRows = await supabase
            .from('subtasks')
            .select('task_id')
            .eq('assigned_to', currentUserId);
        final subTaskIds = (mySubRows as List)
            .map((r) => r['task_id'] as String)
            .toSet()
            .toList();
        final directTasks = await supabase
            .from('tasks')
            .select()
            .eq('assigned_to', currentUserId)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false);
        final Map<String, JsonRow> combined = {
          for (final t in (directTasks as List))
            t['id'] as String: JsonRow.from(t)
        };
        final missingIds =
            subTaskIds.where((id) => !combined.containsKey(id)).toList();
        if (missingIds.isNotEmpty) {
          final extra = await supabase
              .from('tasks')
              .select()
              .inFilter('id', missingIds)
              .isFilter('deleted_at', null);
          for (final t in (extra as List)) {
            combined[t['id'] as String] = JsonRow.from(t);
          }
        }
        data = combined.values.toList();
      } else {
        data = await supabase
            .from('tasks')
            .select()
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false)
            .limit(250);
      }

      final taskRows = data.map((e) => JsonRow.from(e)).toList();
      final taskIds = taskRows.map((t) => t['id'] as String).toList();

      final subs = <JsonRow>[];
      const chunk = 150;
      for (int i = 0; i < taskIds.length; i += chunk) {
        final end =
            (i + chunk > taskIds.length) ? taskIds.length : i + chunk;
        final part = await supabase
            .from('subtasks')
            .select()
            .inFilter('task_id', taskIds.sublist(i, end))
            .order('sort_order', ascending: true);
        subs.addAll((part as List).map((e) => JsonRow.from(e)));
      }

      if (mounted) {
        setState(() {
          _visibleTasks = taskRows;
          _visibleSubtasks = subs;
          loadingTasks = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loadingTasks = false);
    }
  }

  Future<void> _refreshTasks() async {
    await Future.wait([
      _loadVisibleTasks(silent: true),
      _refreshCounts(),
    ]);
  }

  Future<void> _loadInitialData({bool silent = false}) async {
    if (!silent) setState(() => loadingLists = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final results = await Future.wait<dynamic>([
        supabase.from('profiles').select(
            'id, full_name, email, username, short_id, is_active, is_super_admin, is_support_agent'),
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

      final loadedLists = List<JsonRow>.from(listData);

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

      await Future.wait([
        _loadVisibleTasks(silent: silent),
        _refreshCounts(),
      ]);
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
      if (mounted) {
        setState(() => currentListMembers = List<JsonRow>.from(data));
      }
    } catch (_) {}
  }

  void _selectList(String? listId, {String filter = 'all'}) {
    setState(() {
      isEditingListTitle = false;
      selectedListId = listId;
      smartFilter = filter;
      starredListFilterId = null;
      overdueListFilterId = null;
      selectedTaskId = null;
      currentListMembers = [];
      selectionMode = false;
      selectedTaskIds.clear();
      _lastTaskSelectIndex = null;
    });
    if (listId != null) unawaited(_loadMembers(listId));
    unawaited(_loadVisibleTasks());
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

  void _toggleListSelection(String listId, {int? index}) {
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    setState(() {
      if (isShift && index != null && _lastListSelectIndex != null) {
        final start =
            _lastListSelectIndex! < index ? _lastListSelectIndex! : index;
        final end =
            _lastListSelectIndex! > index ? _lastListSelectIndex! : index;
        listSelectionMode = true;
        for (int i = start; i <= end && i < lists.length; i++) {
          selectedListIds.add(lists[i]['id'] as String);
        }
      } else {
        if (selectedListIds.contains(listId)) {
          selectedListIds.remove(listId);
          if (selectedListIds.isEmpty) listSelectionMode = false;
        } else {
          listSelectionMode = true;
          selectedListIds.add(listId);
        }
        if (index != null) _lastListSelectIndex = index;
      }
    });
  }

  void _exitListSelectionMode() {
    setState(() {
      listSelectionMode = false;
      selectedListIds.clear();
      _lastListSelectIndex = null;
    });
  }

  void _openTaskById(String taskId, List<String> allTags) {
    final isDesktop = MediaQuery.of(context).size.width >= 920;
    final task = _visibleTasks.where((t) => t['id'] == taskId).firstOrNull;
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

  void _openTicketsScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TicketsScreen(
          isStaff: isTicketStaff,
          currentUserName: currentUserName,
          currentUserEmail: currentUserEmail,
          currentUserShortId: currentUserShortId,
        ),
      ),
    );
  }

  void _toggleTaskSelection(
    String taskId, {
    int? index,
    List<JsonRow>? orderedList,
  }) {
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    setState(() {
      if (isShift &&
          index != null &&
          _lastTaskSelectIndex != null &&
          orderedList != null) {
        final start =
            _lastTaskSelectIndex! < index ? _lastTaskSelectIndex! : index;
        final end =
            _lastTaskSelectIndex! > index ? _lastTaskSelectIndex! : index;
        selectionMode = true;
        for (int i = start; i <= end && i < orderedList.length; i++) {
          selectedTaskIds.add(orderedList[i]['id'] as String);
        }
      } else {
        if (selectedTaskIds.contains(taskId)) {
          selectedTaskIds.remove(taskId);
          if (selectedTaskIds.isEmpty) selectionMode = false;
        } else {
          selectionMode = true;
          selectedTaskIds.add(taskId);
        }
        if (index != null) _lastTaskSelectIndex = index;
      }
    });
  }

  void _selectTaskGroup(List<JsonRow> group) {
    final ids = group.map((t) => t['id'] as String).toSet();
    if (ids.isEmpty) return;
    setState(() {
      final allAlready = ids.every(selectedTaskIds.contains);
      if (allAlready) {
        selectedTaskIds.removeAll(ids);
        if (selectedTaskIds.isEmpty) selectionMode = false;
      } else {
        selectionMode = true;
        selectedTaskIds.addAll(ids);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      selectionMode = false;
      selectedTaskIds.clear();
      _lastTaskSelectIndex = null;
    });
  }

  List<String> _getEditableSelectedTaskIds() {
    final taskMap = {for (final t in _visibleTasks) t['id'] as String: t};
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

void _startInlineListRename(JsonRow list) {
    final lid = list['id'] as String;
    if (!_isOwnerOfList(lid)) return;
    listTitleEditCtrl.text = (list['title'] ?? '').toString();
    setState(() => isEditingListTitle = true);
  }

  void _cancelInlineListRename() {
    setState(() => isEditingListTitle = false);
  }

  Future<void> _commitInlineListRename(JsonRow list) async {
    final lid = list['id'] as String;
    final newTitle = listTitleEditCtrl.text.trim();
    setState(() => isEditingListTitle = false);
    if (newTitle.isEmpty || newTitle == list['title']) return;
    setState(() {
      final idx = lists.indexWhere((l) => l['id'] == lid);
      if (idx != -1) lists[idx]['title'] = newTitle;
    });
    try {
      await supabase.from('lists').update({'title': newTitle}).eq('id', lid);
      _showMsg(tr('نام لیست تغییر کرد.', 'List renamed.'));
    } catch (e) {
      await _loadInitialData(silent: true);
      _showMsg('$e');
    }
  }


  Future<void> _renameListDialog(JsonRow list) async {
    final lid = list['id'] as String;
    if (!_isOwnerOfList(lid)) {
      _showMsg(tr('فقط مدیر لیست می‌تواند نام آن را تغییر دهد.',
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
                    : tr('با کارهای احتمالی داخل این لیست چه کار کنیم؟',
                        'What should happen to tasks inside this list?'),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              RadioListTile<bool>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(tr(
                  'فقط لیست پاک شود و کارها به «همه کارها» (بدون لیست) منتقل شوند',
                  'Delete list only; keep tasks in All Tasks (no list)',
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
            selectedListId =
                lists.isNotEmpty ? lists.first['id'] as String : null;
            selectedTaskId = null;
          }
          listSelectionMode = false;
          selectedListIds.clear();
        });
      }

      await _refreshTasks();
      await _refreshStorage();
      _showMsg(
        deleteTasks
            ? tr('لیست و کارهای داخل آن حذف شدند.', 'List and its tasks deleted.')
            : tr('لیست حذف شد و کارهای آن به «همه کارها» منتقل شدند.',
                'List deleted; tasks moved to All Tasks.'),
      );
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
              leading: const Icon(Icons.drive_file_rename_outline),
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
        await exportTasksCsvToClipboard(context, list['title'] as String,
            List<JsonRow>.from(rows), profilesMap);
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
                                    dialogMsg = tr('عضو از لیست حذف شد.',
                                        'Member removed.');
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
        builder: (ctx, setD) {
          final hasUnread = items.any((n) => n['is_read'] != true);
          return AlertDialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
            title: Row(
              children: [
                const Icon(Icons.notifications_active_outlined),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('اعلان‌ها و منشن‌ها', 'Notifications'))),
                TextButton(
                  onPressed: !hasUnread
                      ? null
                      : () async {
                          await supabase
                              .from('notifications')
                              .update({'is_read': true})
                              .eq('user_id', currentUserId);
                          setD(() {
                            for (final n in items) {
                              n['is_read'] = true;
                            }
                          });
                          if (mounted) {
                            setState(() => _unreadNotifCount = 0);
                          }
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
                      child: Text(
                          tr('اعلان جدیدی وجود ندارد.', 'No notifications.')),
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
                                fontWeight: unread
                                    ? FontWeight.bold
                                    : FontWeight.normal,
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
                              unawaited(_pollNotifications());
                              if (ctx.mounted) Navigator.pop(ctx);
                              final title = (n['title'] ?? '').toString();
                              if (title.contains('نسخه جدید') && !kIsWeb) {
                                if (mounted) {
                                  await checkForAndroidUpdate(context);
                                }
                                return;
                              }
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
          );
        },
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
      final inserted =
          await supabase.from('tasks').insert(payload).select().single();
      if (mounted) {
        setState(() {
          _visibleTasks.removeWhere((t) => t['id'] == inserted['id']);
          _visibleTasks.insert(0, JsonRow.from(inserted));
        });
      }
      unawaited(_refreshCounts());
    } catch (e) {
      _showMsg('$e');
    }
  }

  Future<void> _reorderActiveTasks(
    List<JsonRow> activeTasks,
    int oldIndex,
    int newIndex,
  ) async {
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;

    final reordered = List<JsonRow>.from(activeTasks);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);

    setState(() {
      for (int i = 0; i < reordered.length; i++) {
        reordered[i]['sort_order'] = i;
      }
      final done =
          _visibleTasks.where((t) => t['is_completed'] == true).toList();
      _visibleTasks = [...reordered, ...done];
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

  bool _isToday(DateTime dt) {
    final now = DateTime.now();
    return dt.year == now.year && dt.month == now.month && dt.day == now.day;
  }

  bool _isOverdue(DateTime dt) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    return dt.isBefore(todayStart);
  }

  List<JsonRow> _getFilteredTasks(Map<String, List<JsonRow>> subtasksByTask) {
    var filtered = _visibleTasks.where((t) {
      if (t['deleted_at'] != null) return false;
      if (selectedListId != null) return t['list_id'] == selectedListId;
      if (smartFilter == 'starred') {
        if (t['is_starred'] != true) return false;
        if (starredListFilterId != null &&
            t['list_id'] != starredListFilterId) {
          return false;
        }
        return true;
      }
      if (smartFilter == 'today') {
        final d = DateTime.tryParse((t['due_date'] as String?) ?? '')?.toLocal();
        return d != null && _isToday(d);
      }
      if (smartFilter == 'overdue') {
        final d = DateTime.tryParse((t['due_date'] as String?) ?? '')?.toLocal();
        if (t['is_completed'] == true || d == null || !_isOverdue(d)) {
          return false;
        }
        if (overdueListFilterId != null &&
            t['list_id'] != overdueListFilterId) {
          return false;
        }
        return true;
      }
      if (smartFilter == 'assigned') {
        if (t['assigned_to'] == currentUserId) return true;
        final subs = subtasksByTask[t['id']] ?? [];
        return subs.any((s) => s['assigned_to'] == currentUserId);
      }
      if (smartFilter == 'planned') {
        return (t['due_date'] as String?) != null;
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

    if (selectedListId == null && smartFilter == 'overdue') {
      filtered.sort((a, b) {
        final da = (a['due_date'] as String?) ?? '';
        final db = (b['due_date'] as String?) ?? '';
        return overdueNewestFirst ? db.compareTo(da) : da.compareTo(db);
      });
      return filtered;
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

  @override
  Widget build(BuildContext context) => _buildHomeScaffold(context);
}
