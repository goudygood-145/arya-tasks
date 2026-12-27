import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';

const List<String> defaultTagSuggestions = [
  'فوری',
  'مالی',
  'فنی',
  'مشتری',
  'اداری',
  'پیگیری',
  'جلسه',
  'پروژه',
];

class TaskDetailPanel extends StatefulWidget {
  final String taskId;
  final Map<String, JsonRow> profilesMap;
  final List<String> existingTags;
  final bool canEdit;
  final VoidCallback? onClose;
  final VoidCallback? onDeleted;
  final VoidCallback? onTaskChanged;
  final Future<void> Function()? onStorageChanged;

  const TaskDetailPanel({
    super.key,
    required this.taskId,
    required this.profilesMap,
    required this.existingTags,
    required this.canEdit,
    this.onClose,
    this.onDeleted,
    this.onTaskChanged,
    this.onStorageChanged,
  });

  @override
  State<TaskDetailPanel> createState() => _TaskDetailPanelState();
}

class _TaskDetailPanelState extends State<TaskDetailPanel> {
  final subtaskCtrl = TextEditingController();
  final commentCtrl = TextEditingController();
  final tagCtrl = TextEditingController();
  final ScrollController _chatScrollCtrl = ScrollController();
  final FocusNode _commentFocusNode = FocusNode();

  bool uploadingFile = false;
  List<JsonRow> listMembers = [];
  String? loadedListId;
  String? selectedSubtaskAssignee;

  // داده‌های کش‌شده در حافظه (بدون پرش و لود تکراری)
  JsonRow? _taskData;
  bool _loadingTask = true;
  List<JsonRow> _subtasks = [];
  List<JsonRow> _attachments = [];
  List<JsonRow> _comments = [];
  List<JsonRow> _logs = [];

  // انتخاب چندتایی سابتسک‌ها (پشتیبانی از Ctrl و Shift)
  final Set<String> _selectedSubtaskIds = {};
  int? _lastSubtaskIndex;
  final Set<String> _deletingSubtaskIds = {};
  String? _editingSubtaskId;
  final TextEditingController _inlineSubtaskCtrl = TextEditingController();

  // مدیریت پیام‌های خوانده‌نشده (گوی سبز)
  final Set<String> _visibleUnreadCommentIds = {};
  bool _initialUnreadCaptured = false;
  Timer? _markReadTimer;

  StreamSubscription<List<JsonRow>>? _taskSub;
  StreamSubscription<List<JsonRow>>? _subtasksSub;
  StreamSubscription<List<JsonRow>>? _attachmentsSub;
  StreamSubscription<List<JsonRow>>? _commentsSub;
  StreamSubscription<List<JsonRow>>? _logsSub;

  String? _mentionQuery;
  int _mentionHighlightIndex = 0;
  JsonRow? _replyingTo;

  String get currentUid => supabase.auth.currentUser!.id;
  String get currentUserName =>
      (widget.profilesMap[currentUid]?['full_name'] as String?) ??
      (supabase.auth.currentUser?.email ?? 'کاربر');
  bool get isSuperAdmin =>
      widget.profilesMap[currentUid]?['is_super_admin'] == true;

  @override
  void initState() {
    super.initState();
    commentCtrl.addListener(_onCommentTextChanged);
    _commentFocusNode.onKeyEvent = _handleMentionKeyEvent;
    _bindStreams();
  }

  @override
  void didUpdateWidget(covariant TaskDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId) {
      _cancelStreams();
      _markReadTimer?.cancel();
      setState(() {
        _taskData = null;
        _loadingTask = true;
        _subtasks = [];
        _attachments = [];
        _comments = [];
        _logs = [];
        loadedListId = null;
        listMembers = [];
        _replyingTo = null;
        _mentionQuery = null;
        _mentionHighlightIndex = 0;
        _selectedSubtaskIds.clear();
        _lastSubtaskIndex = null;
        _deletingSubtaskIds.clear();
        _editingSubtaskId = null;
        _visibleUnreadCommentIds.clear();
        _initialUnreadCaptured = false;
      });
      _bindStreams();
    }
  }

  void _cancelStreams() {
    _taskSub?.cancel();
    _subtasksSub?.cancel();
    _attachmentsSub?.cancel();
    _commentsSub?.cancel();
    _logsSub?.cancel();
  }

  void _scrollChatToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_chatScrollCtrl.hasClients) return;
      final target = _chatScrollCtrl.position.maxScrollExtent;
      if (animated) {
        _chatScrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _chatScrollCtrl.jumpTo(target);
      }
    });
  }

  void _scheduleMarkCommentsRead() {
    _markReadTimer?.cancel();
    _markReadTimer = Timer(const Duration(milliseconds: 2200), () async {
      if (!mounted) return;
      try {
        await supabase.rpc('mark_task_comments_read', params: {
          'p_task_id': widget.taskId,
          'p_user_name': currentUserName,
        });
      } catch (_) {}
      if (mounted && _visibleUnreadCommentIds.isNotEmpty) {
        setState(() => _visibleUnreadCommentIds.clear());
      }
    });
  }

  void _bindStreams() {
    final tid = widget.taskId;

    _taskSub = supabase
        .from('tasks')
        .stream(primaryKey: ['id'])
        .eq('id', tid)
        .listen((rows) {
      if (!mounted) return;
      final t = rows.isNotEmpty ? rows.first : null;
      setState(() {
        _taskData = t;
        _loadingTask = false;
      });
      if (t != null) {
        _fetchMembersForTask(t['list_id'] as String?);
      }
    });

    _subtasksSub = supabase
        .from('subtasks')
        .stream(primaryKey: ['id'])
        .eq('task_id', tid)
        .order('created_at', ascending: true)
        .listen((rows) {
      if (!mounted) return;
      final sorted = List<JsonRow>.from(rows)
        ..removeWhere((x) => _deletingSubtaskIds.contains(x['id']))
        ..sort((a, b) {
          final oa = (a['sort_order'] as num?)?.toInt() ?? 0;
          final ob = (b['sort_order'] as num?)?.toInt() ?? 0;
          if (oa != ob) return oa.compareTo(ob);
          return (a['created_at'] ?? '')
              .toString()
              .compareTo((b['created_at'] ?? '').toString());
        });
      setState(() => _subtasks = sorted);
    });

    _attachmentsSub = supabase
        .from('task_attachments')
        .stream(primaryKey: ['id'])
        .eq('task_id', tid)
        .order('created_at', ascending: true)
        .listen((rows) {
      if (mounted) setState(() => _attachments = rows);
    });

    _commentsSub = supabase
        .from('comments')
        .stream(primaryKey: ['id'])
        .eq('task_id', tid)
        .order('created_at', ascending: true)
        .listen((rows) {
      if (!mounted) return;
      final prevLen = _comments.length;

      final newUnread = <String>[];
      for (final c in rows) {
        final cid = c['id'] as String;
        final senderId = c['user_id'] as String?;
        if (senderId == currentUid) continue;
        final readBy = (c['read_by'] is Map) ? (c['read_by'] as Map) : {};
        if (!readBy.containsKey(currentUid)) {
          newUnread.add(cid);
        }
      }

      setState(() {
        _comments = rows;
        if (!_initialUnreadCaptured) {
          _initialUnreadCaptured = true;
          _visibleUnreadCommentIds.addAll(newUnread);
        } else if (newUnread.isNotEmpty) {
          _visibleUnreadCommentIds.addAll(newUnread);
        }
      });

      if (newUnread.isNotEmpty) {
        _scheduleMarkCommentsRead();
      }
      if (rows.length != prevLen) {
        _scrollChatToBottom(animated: prevLen > 0);
      }
    });

    if (isSuperAdmin) {
      _logsSub = supabase
          .from('activity_logs')
          .stream(primaryKey: ['id'])
          .eq('task_id', tid)
          .order('created_at', ascending: false)
          .listen((rows) {
        if (mounted) setState(() => _logs = rows);
      });
    }
  }

  @override
  void dispose() {
    _markReadTimer?.cancel();
    _cancelStreams();
    commentCtrl.removeListener(_onCommentTextChanged);
    subtaskCtrl.dispose();
    commentCtrl.dispose();
    tagCtrl.dispose();
    _chatScrollCtrl.dispose();
    _commentFocusNode.dispose();
    _inlineSubtaskCtrl.dispose();
    super.dispose();
  }

  void _onCommentTextChanged() {
    final text = commentCtrl.text;
    final sel = commentCtrl.selection;
    final cursor = sel.baseOffset >= 0 ? sel.baseOffset : text.length;
    final beforeCursor = text.substring(0, cursor.clamp(0, text.length));
    final match = RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(beforeCursor);
    final newQuery = match?.group(1);
    if (newQuery != _mentionQuery) {
      setState(() {
        _mentionQuery = newQuery;
        _mentionHighlightIndex = 0;
      });
    }
  }

  KeyEventResult _handleMentionKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final candidates = _getMentionCandidates();
    if (_mentionQuery == null || candidates.isEmpty) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _mentionHighlightIndex =
            (_mentionHighlightIndex + 1) % candidates.length;
      });
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _mentionHighlightIndex =
            (_mentionHighlightIndex - 1 + candidates.length) %
                candidates.length;
      });
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.logicalKey == LogicalKeyboardKey.tab) {
      final p =
          candidates[_mentionHighlightIndex.clamp(0, candidates.length - 1)];
      final uname = (p['username'] ?? '').toString();
      final fname = (p['full_name'] ?? '').toString();
      final emailPrefix = (p['email'] ?? '').toString().split('@').first;
      final handle = uname.isNotEmpty
          ? uname
          : (fname.isNotEmpty ? fname : emailPrefix);
      _insertMention(handle);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      setState(() => _mentionQuery = null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _insertMention(String handle) {
    final text = commentCtrl.text;
    final sel = commentCtrl.selection;
    final cursor = sel.baseOffset >= 0 ? sel.baseOffset : text.length;
    final beforeCursor = text.substring(0, cursor.clamp(0, text.length));
    final afterCursor = text.substring(cursor.clamp(0, text.length));
    final replaced = beforeCursor.replaceFirst(
      RegExp(r'@([^\s@]*)$'),
      '@$handle ',
    );
    commentCtrl.value = TextEditingValue(
      text: replaced + afterCursor,
      selection: TextSelection.collapsed(offset: replaced.length),
    );
    setState(() {
      _mentionQuery = null;
      _mentionHighlightIndex = 0;
    });
    _commentFocusNode.requestFocus();
  }

  List<JsonRow> _getMentionCandidates() {
    if (_mentionQuery == null) return [];
    final q = _mentionQuery!.toLowerCase();
    final source = listMembers.isNotEmpty
        ? listMembers
            .map((m) => m['profiles'] as JsonRow?)
            .whereType<JsonRow>()
            .toList()
        : widget.profilesMap.values.toList();

    return source.where((p) {
      final uname = (p['username'] ?? '').toString().toLowerCase();
      final fname = (p['full_name'] ?? '').toString().toLowerCase();
      final email = (p['email'] ?? '').toString().toLowerCase();
      if (q.isEmpty) return true;
      return uname.contains(q) || fname.contains(q) || email.contains(q);
    }).take(6).toList();
  }

  Future<void> _fetchMembersForTask(String? listId) async {
    if (listId == null || loadedListId == listId) return;
    loadedListId = listId;
    try {
      final data = await supabase
          .from('list_members')
          .select('user_id, role, profiles(id, full_name, email, username)')
          .eq('list_id', listId);
      if (mounted) {
        setState(() {
          listMembers = List<JsonRow>.from(data);
        });
      }
    } catch (_) {}
  }

  Future<void> _notifyListMembers(
    JsonRow task, {
    required String title,
    required String body,
    Set<String>? excludeUserIds,
  }) async {
    final recipients = <String>{};
    for (final m in listMembers) {
      final uid = m['user_id'] as String?;
      if (uid != null) recipients.add(uid);
    }
    final assigned = task['assigned_to'] as String?;
    if (assigned != null) recipients.add(assigned);
    final creator = task['created_by'] as String?;
    if (creator != null) recipients.add(creator);

    recipients.remove(currentUid);
    if (excludeUserIds != null) {
      recipients.removeAll(excludeUserIds);
    }

    for (final uid in recipients) {
      await sendAppNotification(
        targetUserId: uid,
        title: title,
        body: body,
        taskId: widget.taskId,
        listId: task['list_id'] as String?,
      );
    }
  }

  Future<void> _reorderSubtasks(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;
    setState(() {
      final item = _subtasks.removeAt(oldIndex);
      _subtasks.insert(newIndex, item);
      for (int i = 0; i < _subtasks.length; i++) {
        _subtasks[i]['sort_order'] = i;
      }
    });
    for (int i = 0; i < _subtasks.length; i++) {
      await supabase
          .from('subtasks')
          .update({'sort_order': i}).eq('id', _subtasks[i]['id']);
    }
    widget.onTaskChanged?.call();
  }

  void _handleSubtaskTap(int index, String subId) {
    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;

    if (!isCtrl && !isShift && _selectedSubtaskIds.isEmpty) return;

    setState(() {
      if (isShift && _lastSubtaskIndex != null) {
        final start =
            _lastSubtaskIndex! < index ? _lastSubtaskIndex! : index;
        final end = _lastSubtaskIndex! > index ? _lastSubtaskIndex! : index;
        for (int i = start; i <= end; i++) {
          _selectedSubtaskIds.add(_subtasks[i]['id'] as String);
        }
      } else {
        if (_selectedSubtaskIds.contains(subId)) {
          _selectedSubtaskIds.remove(subId);
        } else {
          _selectedSubtaskIds.add(subId);
        }
        _lastSubtaskIndex = index;
      }
    });
  }

  Future<void> _bulkDeleteSelectedSubtasks(JsonRow task) async {
    if (_selectedSubtaskIds.isEmpty) return;
    final ids = _selectedSubtaskIds.toList();
    setState(() => _selectedSubtaskIds.clear());
    await supabase.from('subtasks').delete().inFilter('id', ids);
    await logActivity(widget.taskId, currentUserName,
        '${toPersianDigits(ids.length.toString())} زیروظیفه را حذف کرد');
    widget.onTaskChanged?.call();
  }

  Future<void> _bulkToggleSelectedSubtasks(bool done) async {
    if (_selectedSubtaskIds.isEmpty) return;
    final ids = _selectedSubtaskIds.toList();
    setState(() => _selectedSubtaskIds.clear());
    if (done) await playTickSound();
    await supabase.from('subtasks').update({
      'is_completed': done,
      'completed_by': done ? currentUid : null,
      'completed_by_name': done ? currentUserName : '',
      'completed_at': done ? DateTime.now().toUtc().toIso8601String() : null,
    }).inFilter('id', ids);
    widget.onTaskChanged?.call();
  }

  void _showCommentReadDetails(JsonRow comment) {
    final rawReadBy = (comment['read_by'] is Map)
        ? Map<String, dynamic>.from(comment['read_by'])
        : <String, dynamic>{};
    final senderId = comment['user_id'] as String?;
    rawReadBy.remove(senderId);

    final readers = rawReadBy.entries.toList()
      ..sort((a, b) {
        final ta = (a.value is Map ? a.value['read_at'] : '').toString();
        final tb = (b.value is Map ? b.value['read_at'] : '').toString();
        return tb.compareTo(ta);
      });

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Row(
          children: [
            const Icon(Icons.done_all_rounded, color: Color(0xFF16A34A)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${tr('دیده شده توسط', 'Read by')} (${toPersianDigits(readers.length.toString())})',
                style: const TextStyle(fontSize: 15),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${tr('زمان ارسال:', 'Sent:')} ${formatAppDate(comment['created_at'] as String?, withTime: true)}',
                style: const TextStyle(fontSize: 11.5, color: Colors.grey),
              ),
              const Divider(height: 16),
              if (readers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    tr('هنوز فرد دیگری این پیام را ندیده است.',
                        'No one else has seen this message yet.'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: readers.length,
                    itemBuilder: (_, i) {
                      final entry = readers[i];
                      final info = entry.value is Map
                          ? Map<String, dynamic>.from(entry.value)
                          : <String, dynamic>{};
                      final name = (info['name'] ??
                              widget.profilesMap[entry.key]?['full_name'] ??
                              'همکار')
                          .toString();
                      final readAt = info['read_at'] as String?;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.done_all_rounded,
                            size: 16, color: Color(0xFF16A34A)),
                        title: Text(name, style: const TextStyle(fontSize: 13)),
                        subtitle: Text(
                          formatAppDate(readAt, withTime: true),
                          style: const TextStyle(fontSize: 11),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('بستن', 'Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _editTaskTitleDialog(JsonRow task) async {
    if (!widget.canEdit || task['is_completed'] == true) return;
    final ctrl = TextEditingController(text: (task['title'] ?? '').toString());
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('ویرایش عنوان کار', 'Edit Task Title')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          decoration: const InputDecoration(border: OutlineInputBorder()),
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
    if (newTitle != null &&
        newTitle.isNotEmpty &&
        newTitle != task['title']) {
      await supabase
          .from('tasks')
          .update({'title': newTitle}).eq('id', task['id']);
      await logActivity(widget.taskId, currentUserName,
          'عنوان کار را از «${task['title']}» به «$newTitle» تغییر داد');
      await _notifyListMembers(
        task,
        title: '$currentUserName ${tr('عنوان کار را تغییر داد', 'renamed a task')}',
        body: newTitle,
      );
      widget.onTaskChanged?.call();
    }
  }

  Future<void> _editMainNoteDialog(JsonRow task) async {
    if (!widget.canEdit || task['is_completed'] == true) return;
    final oldNote = (task['notes'] ?? '').toString();
    final ctrl = TextEditingController(text: oldNote);

    final newNote = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        title: Row(
          children: [
            const Icon(Icons.description_outlined),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('توضیحات و یادداشت کار', 'Task Notes')),
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 10,
            minLines: 5,
            style: const TextStyle(fontSize: 13.5, height: 1.5),
            decoration: InputDecoration(
              hintText: tr(
                'اطلاعات کلی، جزئیات یا یادداشت‌های این کار را اینجا بنویسید...',
                'Write task details or notes here...',
              ),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('انصراف', 'Cancel')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            icon: const Icon(Icons.save_outlined, size: 18),
            label: Text(tr('ذخیره یادداشت', 'Save Note')),
          ),
        ],
      ),
    );

    if (newNote == null || newNote == oldNote) return;

    await supabase
        .from('tasks')
        .update({'notes': newNote}).eq('id', task['id']);
    await supabase.from('note_history').insert({
      'task_id': widget.taskId,
      'content': newNote,
      'author_id': currentUid,
      'author_name': currentUserName,
      'action': oldNote.isEmpty ? 'created' : 'updated',
    });
    await logActivity(
      widget.taskId,
      currentUserName,
      oldNote.isEmpty
          ? 'توضیحات کار را ثبت کرد'
          : 'توضیحات کار را ویرایش کرد',
    );
    await _notifyListMembers(
      task,
      title:
          '$currentUserName ${tr('توضیحات کار را ویرایش کرد', 'updated task notes')}',
      body: '${task['title']}',
    );
    widget.onTaskChanged?.call();
  }

  Future<void> _showNoteHistoryDialog() async {
    final rows = await supabase
        .from('note_history')
        .select()
        .eq('task_id', widget.taskId)
        .order('created_at', ascending: false);
    final entries = List<JsonRow>.from(rows);
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        title: Text(tr('تاریخچه تغییرات توضیحات', 'Note Edit History')),
        content: SizedBox(
          width: 440,
          child: entries.isEmpty
              ? Text(tr('سابقه‌ای ثبت نشده است.', 'No history recorded.'))
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => const Divider(height: 14),
                    itemBuilder: (_, i) {
                      final n = entries[i];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                (n['author_name'] ?? '').toString(),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 12),
                              ),
                              const Spacer(),
                              Text(
                                formatAppDate(n['created_at'] as String?,
                                    withTime: true),
                                style: const TextStyle(
                                    fontSize: 10.5, color: Colors.grey),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          _buildClickableText((n['content'] ?? '').toString()),
                        ],
                      );
                    },
                  ),
                ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('بستن', 'Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleTaskCompleted(JsonRow task, bool newVal) async {
    if (!widget.canEdit) return;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    if (!newVal) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('بازگشایی مجدد کار', 'Reopen Task')),
          content: Text(
            tr(
              'با برداشتن تیک، امکان ویرایش مجدد این کار و زیروظایف آن فعال می‌شود و زمان بازگشایی و تمام تغییرات بعدی به‌صورت دقیق در سابقه ثبت خواهد شد. ادامه می‌دهید؟',
              'Reopen this task? Editing will be re-enabled and all subsequent changes will be logged.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('بازگشایی', 'Reopen')),
            ),
          ],
        ),
      );
      if (confirm != true) return;

      await supabase.from('tasks').update({
        'is_completed': false,
        'reopened_at': nowIso,
      }).eq('id', task['id']);
      await supabase
          .from('subtasks')
          .update({'is_locked': false}).eq('task_id', widget.taskId);
      await supabase
          .from('comments')
          .update({'is_locked': false}).eq('task_id', widget.taskId);
      await supabase
          .from('note_history')
          .update({'is_locked': false}).eq('task_id', widget.taskId);

      await logActivity(
          widget.taskId, currentUserName, 'تیک کار را برداشت (بازگشایی مجدد)');
      await _notifyListMembers(
        task,
        title: '$currentUserName ${tr('تیک کار را برداشت', 'reopened a task')}',
        body: (task['title'] ?? '').toString(),
      );
      widget.onTaskChanged?.call();
      return;
    }

    await playTickSound();
    await supabase.from('tasks').update({
      'is_completed': true,
      'completed_at': nowIso,
      'completed_by': currentUid,
      'completed_by_name': currentUserName,
    }).eq('id', task['id']);

    await logActivity(
        widget.taskId, currentUserName, 'کار را تیک زد (انجام شد)');
    await _notifyListMembers(
      task,
      title:
          '$currentUserName ${tr('کار را انجام داد (تیک زد)', 'completed a task')}',
      body: (task['title'] ?? '').toString(),
    );
    
    if (mounted) {
      await promptCleanupTaskAttachmentsOnComplete(
        context,
        taskId: widget.taskId,
        actorName: currentUserName,
        onStorageChanged: widget.onStorageChanged,
      );
    }

    final rec = (task['recurrence'] as String?) ?? 'none';
    if (rec != 'none') {
      final baseDate =
          DateTime.tryParse((task['due_date'] as String?) ?? '') ??
              DateTime.now();
      DateTime nextDate = baseDate;
      if (rec == 'daily') nextDate = baseDate.add(const Duration(days: 1));
      if (rec == 'weekly') nextDate = baseDate.add(const Duration(days: 7));
      if (rec == 'monthly') {
        nextDate = DateTime(baseDate.year, baseDate.month + 1, baseDate.day);
      }
      await supabase.from('tasks').insert({
        'list_id': task['list_id'],
        'title': task['title'],
        'notes': task['notes'] ?? '',
        'priority': task['priority'] ?? 'normal',
        'tags': task['tags'] ?? [],
        'recurrence': rec,
        'due_date':
            DateTime.utc(nextDate.year, nextDate.month, nextDate.day, 12)
                .toIso8601String(),
        'assigned_to': task['assigned_to'],
        'created_by': currentUid,
        'created_by_name': currentUserName,
      });
      _showMsg(tr('کار تکرارشونده برای دوره بعدی ساخته شد.',
          'Next recurring task created.'));
    }
    widget.onTaskChanged?.call();
  }

  Future<void> _softDeleteTask(JsonRow task) async {
    if (!widget.canEdit) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('انتقال به سطل زباله', 'Move to Trash')),
        content: Text(
          tr(
            'با حذف این کار، خود تسک، یادداشت‌ها و فایل‌های ضمیمه آن تا ۳۰ روز در سطل زباله شما باقی می‌مانند و قابل بازیابی هستند و پس از آن به‌صورت خودکار حذف می‌شوند. آیا مطمئن هستید؟',
            'This task, its notes, and attachments will remain in Trash for 30 days before automatic removal. Continue?',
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
            child: Text(tr('تأیید و حذف', 'Delete')),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await supabase.from('tasks').update({
      'deleted_at': DateTime.now().toUtc().toIso8601String(),
      'deleted_by': currentUid,
    }).eq('id', widget.taskId);
    await logActivity(
        widget.taskId, currentUserName, 'کار را به سطل زباله منتقل کرد');
    await _notifyListMembers(
      task,
      title: '$currentUserName ${tr('کاری را حذف کرد', 'deleted a task')}',
      body: (task['title'] ?? '').toString(),
    );
    widget.onDeleted?.call();
  }

  Future<void> _pickDueDate(JsonRow task) async {
    if (!widget.canEdit || task['is_completed'] == true) return;
    final initial = DateTime.tryParse(task['due_date'] ?? '') ?? DateTime.now();
    final picked = await pickAppDate(context, initialDate: initial);
    if (picked != null) {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final pickedDay = DateTime(picked.year, picked.month, picked.day);

      if (pickedDay.isBefore(todayStart) && mounted) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.orange),
                const SizedBox(width: 8),
                Text(tr('هشدار تاریخ گذشته', 'Past Date Warning')),
              ],
            ),
            content: Text(
              tr(
                'تاریخ انتخاب‌شده (${formatAppDate(picked.toIso8601String())}) مربوط به گذشته است. آیا مطمئن هستید که می‌خواهید این تاریخ را ثبت کنید؟',
                'The selected date (${formatAppDate(picked.toIso8601String())}) is in the past. Are you sure you want to set it?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('انصراف', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('بله، ثبت شود', 'Yes, Set Date')),
              ),
            ],
          ),
        );
        if (confirm != true) return;
      }

      final safeDateIso =
          DateTime.utc(picked.year, picked.month, picked.day, 12)
              .toIso8601String();
      await supabase
          .from('tasks')
          .update({'due_date': safeDateIso}).eq('id', task['id']);
      await logActivity(
        widget.taskId,
        currentUserName,
        'سررسید را به ${formatAppDate(safeDateIso)} تغییر داد',
      );
      widget.onTaskChanged?.call();
    }
  }

  Future<void> _addTag(JsonRow task, String rawTag) async {
    final clean = rawTag.trim().replaceAll('#', '');
    if (clean.isEmpty) return;
    final currentTags = List<String>.from((task['tags'] as List?) ?? []);
    if (!currentTags.contains(clean)) {
      currentTags.add(clean);
      await supabase
          .from('tasks')
          .update({'tags': currentTags}).eq('id', task['id']);
      await logActivity(
          widget.taskId, currentUserName, 'برچسب #$clean اضافه کرد');
      widget.onTaskChanged?.call();
    }
    tagCtrl.clear();
  }

  Future<void> _removeTag(JsonRow task, String tag) async {
    final currentTags = List<String>.from((task['tags'] as List?) ?? []);
    currentTags.remove(tag);
    await supabase
        .from('tasks')
        .update({'tags': currentTags}).eq('id', task['id']);
    await logActivity(widget.taskId, currentUserName, 'برچسب #$tag را حذف کرد');
    widget.onTaskChanged?.call();
  }

  Future<void> _uploadAttachment(JsonRow task) async {
    try {
      final file = await openFile();
      if (file == null) return;
      final bytes = await file.readAsBytes();

      const maxFileBytes = 50 * 1024 * 1024;
      if (bytes.length > maxFileBytes) {
        _showMsg(tr(
          'حجم فایل نباید بیشتر از ۵۰ مگابایت باشد (حجم فایل انتخابی: ${formatBytes(bytes.length)}).',
          'File size cannot exceed 50 MB (selected: ${formatBytes(bytes.length)}).',
        ));
        return;
      }

      setState(() => uploadingFile = true);
      final safePath = buildSafeStoragePath(widget.taskId, file.name);

      await supabase.storage.from('task-files').uploadBinary(safePath, bytes);
      await supabase.from('task_attachments').insert({
        'task_id': widget.taskId,
        'file_name': file.name,
        'file_path': safePath,
        'file_size': bytes.length,
        'uploaded_by': currentUid,
      });

      await logActivity(
          widget.taskId, currentUserName, 'فایل «${file.name}» را ضمیمه کرد');
      await _notifyListMembers(
        task,
        title:
            '$currentUserName ${tr('فایل جدیدی ضمیمه کرد', 'uploaded a file')}',
        body: '${task['title']} ← ${file.name}',
      );
      await widget.onStorageChanged?.call();

      final totalUsed = await fetchTotalStorageBytes();
      final remaining =
          (storageQuotaBytes - totalUsed).clamp(0, storageQuotaBytes);
      if (remaining <= lowStorageThresholdBytes && mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.red),
                const SizedBox(width: 8),
                Text(tr('هشدار پر شدن فضای سرور', 'Low Storage Warning')),
              ],
            ),
            content: Text(
              tr(
                'فایل «${file.name}» آپلود شد، اما حجم باقی‌مانده سرور فقط ${formatBytes(remaining)} است!\nلطفاً مدیر لیست، فایل‌های کارهای تیک‌خورده را پاکسازی کند.',
                'File uploaded, but only ${formatBytes(remaining)} storage remains!',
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
      } else {
        _showMsg(tr('فایل با موفقیت آپلود شد.', 'File uploaded.'));
      }
    } catch (e) {
      _showMsg('${tr('خطا در آپلود:', 'Upload error:')} $e');
    } finally {
      if (mounted) setState(() => uploadingFile = false);
    }
  }

  Future<void> _openAttachment(JsonRow attachment) async {
    try {
      final signedUrl = await supabase.storage
          .from('task-files')
          .createSignedUrl(attachment['file_path'] as String, 3600);
      await launchUrl(Uri.parse(signedUrl),
          mode: LaunchMode.externalApplication);
    } catch (e) {
      _showMsg('$e');
    }
  }

  Future<void> _deleteAttachment(JsonRow task, JsonRow attachment) async {
    try {
      await supabase.storage
          .from('task-files')
          .remove([attachment['file_path'] as String]);
      await supabase
          .from('task_attachments')
          .delete()
          .eq('id', attachment['id']);
      await logActivity(widget.taskId, currentUserName,
          'فایل «${attachment['file_name']}» را حذف کرد');
      await _notifyListMembers(
        task,
        title: '$currentUserName ${tr('فایلی را حذف کرد', 'deleted a file')}',
        body: '${task['title']} ← ${attachment['file_name']}',
      );
      await widget.onStorageChanged?.call();
      _showMsg(tr('فایل حذف شد.', 'File deleted.'));
    } catch (e) {
      _showMsg('$e');
    }
  }

  Future<void> _addSubtask(JsonRow task) async {
    final text = subtaskCtrl.text.trim();
    if (text.isEmpty) return;
    subtaskCtrl.clear();
    final assignee = selectedSubtaskAssignee;
    setState(() => selectedSubtaskAssignee = null);

    await supabase.from('subtasks').insert({
      'task_id': widget.taskId,
      'title': text,
      'assigned_to': assignee,
      'sort_order': _subtasks.length,
    });
    await logActivity(
        widget.taskId, currentUserName, 'زیروظیفه «$text» اضافه کرد');

    final excluded = <String>{};
    if (assignee != null && assignee != currentUid) {
      excluded.add(assignee);
      await sendAppNotification(
        targetUserId: assignee,
        title: tr('زیروظیفه جدید به شما واگذار شد', 'New subtask assigned'),
        body: '${task['title']} ← $text',
        taskId: widget.taskId,
        listId: task['list_id'] as String?,
      );
    }
    await _notifyListMembers(
      task,
      title:
          '$currentUserName ${tr('زیروظیفه جدید اضافه کرد', 'added a subtask')}',
      body: '${task['title']} ← $text',
      excludeUserIds: excluded,
    );
    widget.onTaskChanged?.call();
  }

  Future<void> _deleteSubtaskInstant(JsonRow task, JsonRow sub) async {
    final sid = sub['id'] as String;
    if (_deletingSubtaskIds.contains(sid)) return;
    final subTitle = (sub['title'] ?? '').toString();

    setState(() {
      _deletingSubtaskIds.add(sid);
      _subtasks.removeWhere((x) => x['id'] == sid);
      _selectedSubtaskIds.remove(sid);
      if (_editingSubtaskId == sid) _editingSubtaskId = null;
    });

    try {
      await supabase.from('subtasks').delete().eq('id', sid);
      await logActivity(
          widget.taskId, currentUserName, 'زیروظیفه «$subTitle» را حذف کرد');
      await _notifyListMembers(
        task,
        title:
            '$currentUserName ${tr('زیروظیفه‌ای را حذف کرد', 'deleted a subtask')}',
        body: '${task['title']} ← $subTitle',
      );
      widget.onTaskChanged?.call();
    } catch (e) {
      if (mounted) {
        setState(() => _deletingSubtaskIds.remove(sid));
        _showMsg('$e');
      }
    }
  }

  void _startInlineSubtaskEdit(JsonRow sub) {
    _inlineSubtaskCtrl.text = (sub['title'] ?? '').toString();
    setState(() => _editingSubtaskId = sub['id'] as String);
  }

  Future<void> _commitInlineSubtaskEdit(JsonRow sub) async {
    final sid = sub['id'] as String;
    final oldTitle = (sub['title'] ?? '').toString();
    final newTitle = _inlineSubtaskCtrl.text.trim();
    setState(() => _editingSubtaskId = null);
    if (newTitle.isEmpty || newTitle == oldTitle) return;

    setState(() {
      final idx = _subtasks.indexWhere((x) => x['id'] == sid);
      if (idx != -1) _subtasks[idx]['title'] = newTitle;
    });

    try {
      await supabase
          .from('subtasks')
          .update({'title': newTitle}).eq('id', sid);
      await logActivity(widget.taskId, currentUserName,
          'زیروظیفه «$oldTitle» را به «$newTitle» ویرایش کرد');
      widget.onTaskChanged?.call();
    } catch (e) {
      _showMsg('$e');
    }
  }
  
  Future<void> _editSubtaskDialog(JsonRow task, JsonRow sub) async {
    final editCtrl =
        TextEditingController(text: (sub['title'] ?? '').toString());
    String? newAssignee = sub['assigned_to'] as String?;
    final oldTitle = (sub['title'] ?? '').toString();
    final oldAssignee = sub['assigned_to'] as String?;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('ویرایش زیروظیفه', 'Edit Subtask')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: editCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: tr('متن زیروظیفه', 'Subtask title'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                value: listMembers.any((m) => m['user_id'] == newAssignee)
                    ? newAssignee
                    : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: tr('مسئول زیروظیفه', 'Subtask Assignee'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(tr('بدون مسئول', 'Unassigned')),
                  ),
                  ...listMembers.map((m) {
                    final p = m['profiles'] as JsonRow?;
                    return DropdownMenuItem<String?>(
                      value: m['user_id'] as String,
                      child: Text(
                        (p?['full_name'] ?? p?['email'] ?? 'عضو').toString(),
                      ),
                    );
                  }),
                ],
                onChanged: (v) => setD(() => newAssignee = v),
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
              child: Text(tr('ذخیره', 'Save')),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final newTitle = editCtrl.text.trim();
    if (newTitle.isEmpty) return;

    await supabase.from('subtasks').update({
      'title': newTitle,
      'assigned_to': newAssignee,
    }).eq('id', sub['id']);

    if (newTitle != oldTitle) {
      await logActivity(widget.taskId, currentUserName,
          'زیروظیفه «$oldTitle» را به «$newTitle» ویرایش کرد');
    }
    if (newAssignee != oldAssignee) {
      final targetName = newAssignee != null
          ? (widget.profilesMap[newAssignee]?['full_name'] ?? '')
          : 'بدون مسئول';
      await logActivity(widget.taskId, currentUserName,
          'مسئول زیروظیفه «$newTitle» را به $targetName تغییر داد');
      if (newAssignee != null && newAssignee != currentUid) {
        await sendAppNotification(
          targetUserId: newAssignee!,
          title: tr('زیروظیفه به شما واگذار شد', 'Subtask assigned to you'),
          body: '${task['title']} ← $newTitle',
          taskId: widget.taskId,
          listId: task['list_id'] as String?,
        );
      }
    }
    widget.onTaskChanged?.call();
  }

  Future<void> _addComment(JsonRow task) async {
    final text = commentCtrl.text.trim();
    if (text.isEmpty) return;
    final replyTarget = _replyingTo;
    commentCtrl.clear();
    setState(() {
      _mentionQuery = null;
      _mentionHighlightIndex = 0;
      _replyingTo = null;
    });

    final replyAuthor = replyTarget != null
        ? ((replyTarget['author_name'] as String?)?.isNotEmpty == true
            ? replyTarget['author_name'] as String
            : (widget.profilesMap[replyTarget['user_id']]?['full_name'] ??
                'همکار'))
        : null;

    final payload = <String, dynamic>{
      'task_id': widget.taskId,
      'user_id': currentUid,
      'author_name': currentUserName,
      'content': text,
    };
    if (replyTarget != null) {
      payload['reply_to_id'] = replyTarget['id'];
      payload['reply_to_author'] = replyAuthor;
      payload['reply_to_text'] = (replyTarget['content'] ?? '').toString();
    }

    await supabase.from('comments').insert(payload);

    final notifiedIds = <String>{currentUid};

    final replyUid = replyTarget?['user_id'] as String?;
    if (replyUid != null && !notifiedIds.contains(replyUid)) {
      notifiedIds.add(replyUid);
      await sendAppNotification(
        targetUserId: replyUid,
        title:
            '$currentUserName ${tr('به پیام شما پاسخ داد', 'replied to your message')}',
        body: '${task['title']}: $text',
        taskId: widget.taskId,
        listId: task['list_id'] as String?,
      );
    }

    for (final m in listMembers) {
      final prof = m['profiles'] as JsonRow?;
      final uid = m['user_id'] as String?;
      if (prof == null || uid == null || notifiedIds.contains(uid)) continue;
      final uname = (prof['username'] ?? '').toString();
      final fname = (prof['full_name'] ?? '').toString();
      final emailPrefix = (prof['email'] ?? '').toString().split('@').first;
      final isMentioned = (uname.isNotEmpty &&
              text.toLowerCase().contains('@${uname.toLowerCase()}')) ||
          (fname.isNotEmpty && text.contains('@$fname')) ||
          (emailPrefix.isNotEmpty && text.contains('@$emailPrefix'));
      if (isMentioned) {
        notifiedIds.add(uid);
        await sendAppNotification(
          targetUserId: uid,
          title: '$currentUserName ${tr('شما را منشن کرد', 'mentioned you')}',
          body: '${task['title']}: $text',
          taskId: widget.taskId,
          listId: task['list_id'] as String?,
        );
      }
    }

    await _notifyListMembers(
      task,
      title: '${tr('پیام جدید از', 'New message from')} $currentUserName',
      body: '${task['title']}: $text',
      excludeUserIds: notifiedIds,
    );
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _sectionHeader(String title, IconData icon, ColorScheme cs) {
    return Row(
      children: [
        Icon(icon, size: 16, color: cs.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: cs.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildClickableText(String text, {TextStyle? style}) {
    final regex = RegExp(
      r'((https?:\/\/|www\.)[^\s]+|(\+98|0)?9\d{9}|@[^\s@]+)',
      caseSensitive: false,
    );
    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in regex.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('@')) {
        spans.add(
          TextSpan(
            text: token,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      } else {
        final isPhone = RegExp(r'^(\+98|0)?9\d{9}$').hasMatch(token);
        spans.add(
          TextSpan(
            text: token,
            style: const TextStyle(
              color: Colors.blue,
              decoration: TextDecoration.underline,
            ),
            recognizer: TapGestureRecognizer()
              ..onTap = () async {
                final uri = isPhone
                    ? Uri.parse('tel:$token')
                    : Uri.parse(
                        token.startsWith('http') ? token : 'https://$token',
                      );
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              },
          ),
        );
      }
      lastEnd = match.end;
    }
    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }
    return RichText(
      text: TextSpan(
        style: style ??
            TextStyle(
              fontSize: 12.5,
              color: Theme.of(context).colorScheme.onSurface,
              fontFamily: 'Vazirmatn',
            ),
        children: spans,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingTask) {
      return const Center(child: CircularProgressIndicator());
    }
    final task = _taskData;
    if (task == null) {
      return Center(child: Text(tr('این کار حذف شده است.', 'Task deleted.')));
    }

    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final optionStyle = TextStyle(
      fontSize: 12,
      color: cs.onSurfaceVariant,
      fontFamily: 'Vazirmatn',
    );
    final labelStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: cs.onSurface,
      fontFamily: 'Vazirmatn',
    );
    final hintStyle = TextStyle(
      fontSize: 11.5,
      color: cs.onSurfaceVariant.withAlpha(170),
      fontFamily: 'Vazirmatn',
    );

    final isDone = task['is_completed'] == true;
    final isEditable = widget.canEdit && !isDone;
    final rawDue = task['due_date'] as String?;
    final dueDt = DateTime.tryParse(rawDue ?? '')?.toLocal();
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final isOverdue = !isDone && dueDt != null && dueDt.isBefore(todayStart);
    final dueStr = formatAppDate(rawDue);
    final currentAssignee = task['assigned_to'] as String?;
    final currentPriority = (task['priority'] as String?) ?? 'normal';
    final currentRecurrence = (task['recurrence'] as String?) ?? 'none';
    final currentTags = List<String>.from((task['tags'] as List?) ?? []);
    final mainNote = (task['notes'] ?? '').toString().trim();
    final creatorName =
        (task['created_by_name'] as String?)?.isNotEmpty == true
            ? task['created_by_name'] as String
            : (widget.profilesMap[task['created_by']]?['full_name'] ??
                'نامشخص');

    final allSuggestions = <String>{
      ...defaultTagSuggestions,
      ...widget.existingTags,
    }.where((t) => !currentTags.contains(t)).toList();

    final mentionCandidates = _getMentionCandidates();
    final doneSubCount =
        _subtasks.where((s) => s['is_completed'] == true).length;
    final subPercent =
        _subtasks.isEmpty ? 0.0 : (doneSubCount / _subtasks.length);

    final firstUnreadIndex = _comments
        .indexWhere((c) => _visibleUnreadCommentIds.contains(c['id']));

    return Column(
      children: [
        if (widget.onClose != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: cs.surfaceContainerHighest,
            child: Row(
              children: [
                Text(
                  tr('جزئیات کار', 'Task Details'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const Spacer(),
                if (widget.canEdit)
                  IconButton(
                    tooltip: tr('انتقال به سطل زباله', 'Move to Trash'),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => _softDeleteTask(task),
                  ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
        if (isDone)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: Colors.green.withAlpha(30),
            child: Row(
              children: [
                const Icon(Icons.check_circle_outline,
                    size: 16, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr(
                      'تیک خورده توسط ${task['completed_by_name'] ?? ''} (${formatAppDate(task['completed_at'] as String?, withTime: true)}). برای ویرایش کافی است تیک را بردارید.',
                      'Completed. Untick to reopen and edit.',
                    ),
                    style: const TextStyle(fontSize: 11, color: Colors.green),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ۱. عنوان اصلی کار
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      value: isDone,
                      onChanged: widget.canEdit
                          ? (v) => _toggleTaskCompleted(task, v ?? false)
                          : null,
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          task['title'] as String,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            decoration:
                                isDone ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                    ),
                    if (isEditable)
                      IconButton(
                        tooltip: tr('ویرایش عنوان', 'Edit title'),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _editTaskTitleDialog(task),
                      ),
                    if (widget.onClose == null && widget.canEdit)
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.red, size: 20),
                        onPressed: () => _softDeleteTask(task),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10, right: 12),
                  child: Text(
                    '${tr('ایجاد توسط:', 'Created by:')} $creatorName • ${formatAppDate(task['created_at'] as String?, withTime: true)}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: cs.onSurfaceVariant.withAlpha(190),
                    ),
                  ),
                ),

                // ۲. زیروظایف (چک‌لیست با درگ‌اند‌دراپ و انتخاب Ctrl/Shift)
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withAlpha(140)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _sectionHeader(
                                  tr('زیروظایف (چک‌لیست)', 'Subtasks'),
                                  Icons.checklist_rounded,
                                  cs),
                            ),
                            if (_subtasks.isNotEmpty)
                              Text(
                                '${toPersianDigits((subPercent * 100).round().toString())}٪',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF16A34A),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                          ],
                        ),
                        if (_selectedSubtaskIds.isNotEmpty && isEditable) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '${toPersianDigits(_selectedSubtaskIds.length.toString())} ${tr('انتخاب شده', 'selected')}',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold),
                                ),
                                const Spacer(),
                                IconButton(
                                  tooltip: tr('تیک همه', 'Check all'),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.done_all,
                                      size: 17, color: Colors.green),
                                  onPressed: () =>
                                      _bulkToggleSelectedSubtasks(true),
                                ),
                                IconButton(
                                  tooltip: tr('حذف انتخاب‌شده‌ها', 'Delete'),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.delete_outline,
                                      size: 17, color: Colors.red),
                                  onPressed: () =>
                                      _bulkDeleteSelectedSubtasks(task),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.close, size: 16),
                                  onPressed: () => setState(
                                      () => _selectedSubtaskIds.clear()),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_subtasks.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: subPercent,
                              minHeight: 6,
                              backgroundColor: cs.surfaceContainerHighest,
                              valueColor: const AlwaysStoppedAnimation(
                                  Color(0xFF16A34A)),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        if (isEditable) ...[
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: subtaskCtrl,
                                  style: const TextStyle(fontSize: 12.5),
                                  onSubmitted: (_) => _addSubtask(task),
                                  decoration: InputDecoration(
                                    hintText: tr('افزودن زیروظیفه...',
                                        'Add subtask...'),
                                    hintStyle: hintStyle,
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              PopupMenuButton<String?>(
                                tooltip: tr('تعیین مسئول زیروظیفه',
                                    'Assign subtask'),
                                icon: Icon(
                                  Icons.person_add_alt_1_outlined,
                                  size: 20,
                                  color: selectedSubtaskAssignee != null
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                                onSelected: (v) => setState(
                                    () => selectedSubtaskAssignee = v),
                                itemBuilder: (_) => [
                                  PopupMenuItem<String?>(
                                    value: null,
                                    child: Text(tr('بدون مسئول', 'Unassigned'),
                                        style: optionStyle),
                                  ),
                                  ...listMembers.map((m) {
                                    final p = m['profiles'] as JsonRow?;
                                    return PopupMenuItem<String?>(
                                      value: m['user_id'] as String,
                                      child: Text(
                                        (p?['full_name'] ??
                                                p?['email'] ??
                                                'عضو')
                                            .toString(),
                                        style: optionStyle,
                                      ),
                                    );
                                  }),
                                ],
                              ),
                              IconButton.filled(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _addSubtask(task),
                                icon: const Icon(Icons.add, size: 18),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                        ],
                        ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          itemCount: _subtasks.length,
                          onReorder: isEditable
                              ? _reorderSubtasks
                              : (_, __) {},
                          itemBuilder: (_, i) {
                            final s = _subtasks[i];
                            final sid = s['id'] as String;
                            final done = s['is_completed'] == true;
                            final isSelected =
                                _selectedSubtaskIds.contains(sid);
                            final subAssigneeId = s['assigned_to'] as String?;
                            final subAssigneeName = subAssigneeId != null
                                ? (widget.profilesMap[subAssigneeId]
                                        ?['full_name'] ??
                                    '')
                                : '';
                            final compBy =
                                (s['completed_by_name'] ?? '').toString();
                            final compAt = formatAppDate(
                                s['completed_at'] as String?,
                                withTime: true);

                            return Material(
                              key: ValueKey(sid),
                              color: isSelected
                                  ? cs.primaryContainer.withAlpha(110)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  final isCtrl = HardwareKeyboard
                                          .instance.isControlPressed ||
                                      HardwareKeyboard.instance.isMetaPressed;
                                  final isShift =
                                      HardwareKeyboard.instance.isShiftPressed;
                                  if (isCtrl ||
                                      isShift ||
                                      _selectedSubtaskIds.isNotEmpty) {
                                    _handleSubtaskTap(i, sid);
                                  } else if (isEditable &&
                                      _editingSubtaskId != sid) {
                                    _startInlineSubtaskEdit(s);
                                  }
                                },
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  leading: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isEditable)
                                        ReorderableDragStartListener(
                                          index: i,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 2),
                                            child: Icon(
                                              Icons.drag_indicator_rounded,
                                              size: 16,
                                              color: cs.onSurfaceVariant
                                                  .withAlpha(150),
                                            ),
                                          ),
                                        ),
                                      Checkbox(
                                        visualDensity: VisualDensity.compact,
                                        value: done,
                                        onChanged: !isEditable
                                            ? null
                                            : (v) async {
                                                final checked = v ?? false;
                                                if (checked) {
                                                  await playTickSound();
                                                }
                                                await supabase
                                                    .from('subtasks')
                                                    .update({
                                                  'is_completed': checked,
                                                  'completed_by': checked
                                                      ? currentUid
                                                      : null,
                                                  'completed_by_name': checked
                                                      ? currentUserName
                                                      : '',
                                                  'completed_at': checked
                                                      ? DateTime.now()
                                                          .toUtc()
                                                          .toIso8601String()
                                                      : null,
                                                }).eq('id', sid);
                                                await logActivity(
                                                  widget.taskId,
                                                  currentUserName,
                                                  checked
                                                      ? 'زیروظیفه «${s['title']}» را تیک زد'
                                                      : 'تیک زیروظیفه «${s['title']}» را برداشت',
                                                );
                                                await _notifyListMembers(
                                                  task,
                                                  title: checked
                                                      ? '$currentUserName ${tr('زیروظیفه‌ای را تیک زد', 'checked a subtask')}'
                                                      : '$currentUserName ${tr('تیک زیروظیفه‌ای را برداشت', 'unchecked a subtask')}',
                                                  body:
                                                      '${task['title']} ← ${s['title']}',
                                                );
                                                widget.onTaskChanged?.call();
                                              },
                                      ),
                                    ],
                                  ),
                                  title: (_editingSubtaskId == sid && isEditable)
                                      ? Row(
                                          children: [
                                            Expanded(
                                              child: TextField(
                                                controller: _inlineSubtaskCtrl,
                                                autofocus: true,
                                                style: const TextStyle(
                                                    fontSize: 12.5),
                                                decoration:
                                                    const InputDecoration(
                                                  isDense: true,
                                                  contentPadding:
                                                      EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 6),
                                                  border: OutlineInputBorder(),
                                                ),
                                                onSubmitted: (_) =>
                                                    _commitInlineSubtaskEdit(s),
                                              ),
                                            ),
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(
                                                  Icons.check_rounded,
                                                  size: 17,
                                                  color: Color(0xFF16A34A)),
                                              onPressed: () =>
                                                  _commitInlineSubtaskEdit(s),
                                            ),
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(Icons.close,
                                                  size: 16),
                                              onPressed: () => setState(() =>
                                                  _editingSubtaskId = null),
                                            ),
                                          ],
                                        )
                                      : Text(
                                          s['title'] as String,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            decoration: done
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (subAssigneeName.toString().isNotEmpty)
                                        Text(
                                          '${tr('مسئول:', 'Assignee:')} $subAssigneeName',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              color: cs.primary),
                                        ),
                                      if (done && compBy.isNotEmpty)
                                        Text(
                                          '${tr('تیک توسط:', 'Checked by:')} $compBy • $compAt',
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Colors.green),
                                        ),
                                    ],
                                  ),
                                  trailing: !isEditable
                                      ? null
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: tr(
                                                  'ویرایش متن و مسئول',
                                                  'Edit subtask'),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(
                                                  Icons.edit_outlined,
                                                  size: 16),
                                              onPressed: () =>
                                                  _editSubtaskDialog(task, s),
                                            ),
                                            IconButton(
                                              tooltip: tr('حذف', 'Delete'),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: const Icon(Icons.close,
                                                  size: 16, color: Colors.red),
                                              onPressed: () =>
                                                  _deleteSubtaskInstant(
                                                      task, s),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // ۳. کادر متمایز توضیحات و یادداشت اصلی کار
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: isEditable ? () => _editMainNoteDialog(task) : null,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.amber.withAlpha(22)
                          : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? Colors.amber.withAlpha(90)
                            : Colors.amber.shade300,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.description_outlined,
                                size: 17, color: Colors.amber.shade800),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                tr('توضیحات و یادداشت اصلی کار',
                                    'Main Task Notes'),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.amber.shade200
                                      : Colors.amber.shade900,
                                ),
                              ),
                            ),
                            if (isSuperAdmin)
                              IconButton(
                                tooltip: tr('تاریخچه ویرایش یادداشت',
                                    'Note edit history'),
                                visualDensity: VisualDensity.compact,
                                icon: Icon(Icons.history_rounded,
                                    size: 18, color: Colors.amber.shade800),
                                onPressed: _showNoteHistoryDialog,
                              ),
                            if (isEditable)
                              Icon(Icons.edit_note_rounded,
                                  size: 20, color: Colors.amber.shade800),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (mainNote.isEmpty)
                          Text(
                            isEditable
                                ? tr(
                                    'برای افزودن توضیحات یا یادداشت کلیک کنید...',
                                    'Tap to add notes or task details...')
                                : tr('توضیحاتی ثبت نشده است.',
                                    'No notes added.'),
                            style: hintStyle,
                          )
                        else
                          _buildClickableText(
                            mainNote,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: cs.onSurface,
                              fontFamily: 'Vazirmatn',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // ۴. باکس چت و گفت‌وگو (ارتفاع ثابت ۳-۴ پیام آخر + تیک تلگرامی + گوی سبز خوانده‌نشده)
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withAlpha(150)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _sectionHeader(
                                  tr('گفت‌وگو و چت (${toPersianDigits(_comments.length.toString())})',
                                      'Chat (${_comments.length})'),
                                  Icons.chat_bubble_outline_rounded,
                                  cs),
                            ),
                            if (_visibleUnreadCommentIds.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF16A34A),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${toPersianDigits(_visibleUnreadCommentIds.length.toString())} ${tr('جدید', 'new')}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: _comments.isEmpty ? 64 : 250,
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: cs.outlineVariant.withAlpha(110)),
                          ),
                          child: _comments.isEmpty
                              ? Center(
                                  child: Text(
                                    tr('هنوز پیامی ثبت نشده است.',
                                        'No comments yet.'),
                                    style: hintStyle,
                                  ),
                                )
                              : ListView.builder(
                                  controller: _chatScrollCtrl,
                                  padding: const EdgeInsets.all(8),
                                  itemCount: _comments.length,
                                  itemBuilder: (_, i) {
                                    final c = _comments[i];
                                    final cid = c['id'] as String;
                                    final uid = c['user_id'] as String?;
                                    final sender = (c['author_name'] as String?)
                                                ?.isNotEmpty ==
                                            true
                                        ? c['author_name'] as String
                                        : (uid != null
                                            ? (widget.profilesMap[uid]
                                                    ?['full_name'] ??
                                                'همکار')
                                            : 'همکار سابق');
                                    final isMe = uid == currentUid;
                                    final rAuthor =
                                        (c['reply_to_author'] ?? '').toString();
                                    final rText =
                                        (c['reply_to_text'] ?? '').toString();
                                    final isUnread =
                                        _visibleUnreadCommentIds.contains(cid);

                                    final rawReadBy = (c['read_by'] is Map)
                                        ? Map<String, dynamic>.from(
                                            c['read_by'])
                                        : <String, dynamic>{};
                                    rawReadBy.remove(uid);
                                    final readCount = rawReadBy.length;

                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (i == firstUnreadIndex)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 6),
                                            child: Row(
                                              children: [
                                                const Expanded(
                                                    child: Divider(
                                                        color:
                                                            Color(0xFF16A34A))),
                                                Container(
                                                  margin: const EdgeInsets
                                                      .symmetric(horizontal: 8),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 8,
                                                      vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                            0xFF16A34A)
                                                        .withAlpha(30),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                  ),
                                                  child: Text(
                                                    tr('پیام‌های خوانده‌نشده',
                                                        'Unread messages'),
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFF16A34A),
                                                    ),
                                                  ),
                                                ),
                                                const Expanded(
                                                    child: Divider(
                                                        color:
                                                            Color(0xFF16A34A))),
                                              ],
                                            ),
                                          ),
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          onTap: () =>
                                              _showCommentReadDetails(c),
                                          child: Container(
                                            margin: const EdgeInsets.only(
                                                bottom: 6),
                                            padding: const EdgeInsets.all(9),
                                            decoration: BoxDecoration(
                                              color: isMe
                                                  ? cs.primaryContainer
                                                  : cs.surface,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: isUnread
                                                  ? Border.all(
                                                      color: const Color(
                                                          0xFF16A34A),
                                                      width: 1.2)
                                                  : null,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    if (isUnread) ...[
                                                      const Icon(Icons.circle,
                                                          size: 9,
                                                          color: Color(
                                                              0xFF16A34A)),
                                                      const SizedBox(width: 5),
                                                    ],
                                                    Expanded(
                                                      child: Text(
                                                        sender.toString(),
                                                        style: const TextStyle(
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            fontSize: 11.5),
                                                      ),
                                                    ),
                                                    Text(
                                                      formatAppDate(
                                                          c['created_at']
                                                              as String?,
                                                          withTime: true),
                                                      style: TextStyle(
                                                          fontSize: 9.5,
                                                          color: cs
                                                              .onSurfaceVariant),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Icon(
                                                      readCount > 0
                                                          ? Icons
                                                              .done_all_rounded
                                                          : Icons.done_rounded,
                                                      size: 14,
                                                      color: readCount > 0
                                                          ? const Color(
                                                              0xFF16A34A)
                                                          : cs.onSurfaceVariant
                                                              .withAlpha(160),
                                                    ),
                                                    if (isEditable) ...[
                                                      const SizedBox(width: 4),
                                                      InkWell(
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(12),
                                                        onTap: () => setState(
                                                            () =>
                                                                _replyingTo = c),
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets
                                                                  .all(3),
                                                          child: Icon(
                                                              Icons
                                                                  .reply_rounded,
                                                              size: 15,
                                                              color:
                                                                  cs.primary),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                                if (rText.isNotEmpty) ...[
                                                  const SizedBox(height: 5),
                                                  Container(
                                                    width: double.infinity,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                    decoration: BoxDecoration(
                                                      color: cs
                                                          .surfaceContainerHighest
                                                          .withAlpha(150),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border(
                                                        right: BorderSide(
                                                            color: cs.primary,
                                                            width: 3),
                                                      ),
                                                    ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        if (rAuthor.isNotEmpty)
                                                          Text(
                                                            rAuthor,
                                                            style: TextStyle(
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              color: cs.primary,
                                                            ),
                                                          ),
                                                        Text(
                                                          rText,
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            color: cs
                                                                .onSurfaceVariant,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                                const SizedBox(height: 4),
                                                _buildClickableText(
                                                    c['content'] as String),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // ۵. زمان‌بندی، اولویت، مسئول و برچسب‌ها
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withAlpha(140)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionHeader(
                            tr('زمان‌بندی، اولویت و مسئول',
                                'Schedule, Priority & Assignee'),
                            Icons.tune_rounded,
                            cs),
                        const SizedBox(height: 10),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: isEditable ? () => _pickDueDate(task) : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isOverdue
                                  ? Colors.red.withAlpha(28)
                                  : (dueStr.isNotEmpty
                                      ? cs.primaryContainer.withAlpha(90)
                                      : cs.surfaceContainerHighest
                                          .withAlpha(120)),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isOverdue
                                    ? Colors.red.shade600
                                    : (dueStr.isNotEmpty
                                        ? cs.primary.withAlpha(140)
                                        : cs.outlineVariant),
                                width: isOverdue ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isOverdue
                                      ? Icons.warning_amber_rounded
                                      : Icons.calendar_month_rounded,
                                  size: 20,
                                  color: isOverdue
                                      ? Colors.red.shade700
                                      : cs.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isOverdue
                                            ? tr('تاریخ سررسید (تاریخ‌گذشته)',
                                                'Due Date (Overdue)')
                                            : tr('تاریخ سررسید', 'Due Date'),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.bold,
                                          color: isOverdue
                                              ? Colors.red.shade700
                                              : cs.onSurface,
                                        ),
                                      ),
                                      Text(
                                        dueStr.isEmpty
                                            ? tr('انتخاب تاریخ',
                                                'Tap to pick a date')
                                            : dueStr,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: isOverdue
                                              ? Colors.red.shade700
                                              : (dueStr.isNotEmpty
                                                  ? cs.primary
                                                  : cs.onSurfaceVariant),
                                          fontWeight: (isOverdue ||
                                                  dueStr.isNotEmpty)
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (dueStr.isNotEmpty && isEditable)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      Icons.clear,
                                      size: 17,
                                      color: isOverdue
                                          ? Colors.red.shade700
                                          : null,
                                    ),
                                    onPressed: () async {
                                      await supabase.from('tasks').update(
                                          {'due_date': null}).eq(
                                          'id', task['id']);
                                      await logActivity(
                                          widget.taskId,
                                          currentUserName,
                                          'تاریخ سررسید را حذف کرد');
                                      widget.onTaskChanged?.call();
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: currentPriority,
                                style: optionStyle,
                                decoration: InputDecoration(
                                  labelText: tr('اولویت', 'Priority'),
                                  labelStyle: labelStyle,
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: 'normal',
                                    child: Text(tr('عادی', 'Normal'),
                                        style: optionStyle),
                                  ),
                                  DropdownMenuItem(
                                    value: 'medium',
                                    child: Text(
                                      tr('متوسط', 'Medium'),
                                      style: optionStyle.copyWith(
                                          color: Colors.orange.shade700),
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'urgent',
                                    child: Text(
                                      tr('فوری', 'Urgent'),
                                      style: optionStyle.copyWith(
                                          color: Colors.red,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                                onChanged: isEditable
                                    ? (v) async {
                                        if (v == null) return;
                                        await supabase.from('tasks').update(
                                            {'priority': v}).eq(
                                            'id', task['id']);
                                        await logActivity(
                                            widget.taskId,
                                            currentUserName,
                                            'اولویت را به $v تغییر داد');
                                        widget.onTaskChanged?.call();
                                      }
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: currentRecurrence,
                                style: optionStyle,
                                decoration: InputDecoration(
                                  labelText: tr('تکرار', 'Repeat'),
                                  labelStyle: labelStyle,
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  DropdownMenuItem(
                                      value: 'none',
                                      child: Text(tr('بدون تکرار', 'None'),
                                          style: optionStyle)),
                                  DropdownMenuItem(
                                      value: 'daily',
                                      child: Text(tr('روزانه', 'Daily'),
                                          style: optionStyle)),
                                  DropdownMenuItem(
                                      value: 'weekly',
                                      child: Text(tr('هفتگی', 'Weekly'),
                                          style: optionStyle)),
                                  DropdownMenuItem(
                                      value: 'monthly',
                                      child: Text(tr('ماهانه', 'Monthly'),
                                          style: optionStyle)),
                                ],
                                onChanged: isEditable
                                    ? (v) async {
                                        if (v == null) return;
                                        await supabase.from('tasks').update(
                                            {'recurrence': v}).eq(
                                            'id', task['id']);
                                        await logActivity(
                                            widget.taskId,
                                            currentUserName,
                                            'تکرار را به $v تغییر داد');
                                        widget.onTaskChanged?.call();
                                      }
                                    : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          value: listMembers
                                  .any((m) => m['user_id'] == currentAssignee)
                              ? currentAssignee
                              : null,
                          style: optionStyle,
                          decoration: InputDecoration(
                            labelText: tr('مسئول اصلی کار', 'Task Assignee'),
                            labelStyle: labelStyle,
                            prefixIcon:
                                const Icon(Icons.person_outline, size: 18),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            DropdownMenuItem<String?>(
                              value: null,
                              child: Text(tr('تعیین نشده', 'Unassigned'),
                                  style: optionStyle),
                            ),
                            ...listMembers.map((m) {
                              final prof = m['profiles'] as JsonRow?;
                              return DropdownMenuItem<String?>(
                                value: m['user_id'] as String,
                                child: Text(
                                  (prof?['full_name'] ??
                                          prof?['email'] ??
                                          'عضو')
                                      .toString(),
                                  style: optionStyle,
                                ),
                              );
                            }),
                          ],
                          onChanged: isEditable
                              ? (val) async {
                                  await supabase.from('tasks').update(
                                      {'assigned_to': val}).eq(
                                      'id', task['id']);
                                  final targetName = val != null
                                      ? (widget.profilesMap[val]
                                              ?['full_name'] ??
                                          '')
                                      : 'تعیین نشده';
                                  await logActivity(
                                      widget.taskId,
                                      currentUserName,
                                      'مسئول کار را به $targetName تغییر داد');
                                  if (val != null && val != currentUid) {
                                    await sendAppNotification(
                                      targetUserId: val,
                                      title: tr('کار جدید به شما واگذار شد',
                                          'Task assigned to you'),
                                      body: task['title'] as String,
                                      taskId: widget.taskId,
                                      listId: task['list_id'] as String?,
                                    );
                                  }
                                  widget.onTaskChanged?.call();
                                }
                              : null,
                        ),
                        const SizedBox(height: 12),
                        if (currentTags.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: currentTags
                                  .map((t) => Chip(
                                        label: Text('#$t',
                                            style: const TextStyle(
                                                fontSize: 11.5)),
                                        visualDensity: VisualDensity.compact,
                                        onDeleted: isEditable
                                            ? () => _removeTag(task, t)
                                            : null,
                                      ))
                                  .toList(),
                            ),
                          ),
                        if (isEditable)
                          Autocomplete<String>(
                            optionsBuilder: (val) {
                              final q = val.text.trim().replaceAll('#', '');
                              if (q.isEmpty) return allSuggestions.take(5);
                              return allSuggestions.where((s) =>
                                  s.toLowerCase().contains(q.toLowerCase()));
                            },
                            onSelected: (sel) => _addTag(task, sel),
                            fieldViewBuilder: (ctx, ctrl, focus, onSubmit) {
                              return TextField(
                                controller: ctrl,
                                focusNode: focus,
                                onTapOutside: (_) => focus.unfocus(),
                                style: const TextStyle(fontSize: 12.5),
                                onSubmitted: (v) {
                                  _addTag(task, v);
                                  ctrl.clear();
                                },
                                decoration: InputDecoration(
                                  hintText: tr(
                                      'افزودن برچسب (تگ)...', 'Add tag...'),
                                  hintStyle: hintStyle,
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                  suffixIcon: IconButton(
                                    icon: const Icon(Icons.add, size: 18),
                                    onPressed: () {
                                      _addTag(task, ctrl.text);
                                      ctrl.clear();
                                    },
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // ۶. فایل‌های ضمیمه
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withAlpha(140)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _sectionHeader(
                                      tr('فایل‌های ضمیمه', 'Attachments'),
                                      Icons.attach_file_rounded,
                                      cs),
                                  Text(
                                    tr('حداکثر حجم هر فایل: ۵۰ مگابایت',
                                        'Max file size: 50 MB'),
                                    style: hintStyle,
                                  ),
                                ],
                              ),
                            ),
                            if (isEditable)
                              FilledButton.tonalIcon(
                                onPressed: uploadingFile
                                    ? null
                                    : () => _uploadAttachment(task),
                                icon: uploadingFile
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.upload_file_rounded,
                                        size: 16),
                                label: Text(
                                  uploadingFile
                                      ? tr('آپلود...', 'Uploading...')
                                      : tr('افزودن فایل', 'Add File'),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (_attachments.isEmpty)
                          Text(
                            tr('فایلی ضمیمه نشده است.', 'No files attached.'),
                            style: hintStyle,
                          )
                        else
                          ..._attachments.map((f) {
                            final size =
                                (f['file_size'] as num?)?.toInt() ?? 0;
                            return Card(
                              elevation: 0,
                              color: cs.surfaceContainerHighest,
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
                                leading: Icon(Icons.insert_drive_file_outlined,
                                    size: 18, color: cs.primary),
                                title: Text(f['file_name'] as String,
                                    style: const TextStyle(fontSize: 12),
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(formatBytes(size),
                                    style: const TextStyle(fontSize: 10.5)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: tr('دانلود', 'Download'),
                                      icon: const Icon(Icons.download_rounded,
                                          size: 18),
                                      onPressed: () => _openAttachment(f),
                                    ),
                                    if (isEditable)
                                      IconButton(
                                        tooltip: tr('حذف فایل', 'Delete file'),
                                        icon: const Icon(Icons.delete_outline,
                                            color: Colors.red, size: 18),
                                        onPressed: () =>
                                            _deleteAttachment(task, f),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),

                // ۷. سابقه تغییرات (فقط برای مدیران کل)
                if (isSuperAdmin) ...[
                  const Divider(height: 24),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    maintainState: true,
                    title: _sectionHeader(
                        tr('سابقه تغییرات (ویژه مدیر کل)',
                            'Activity Log (Super Admin)'),
                        Icons.history_rounded,
                        cs),
                    children: _logs.isEmpty
                        ? [
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(
                                tr('تغییری ثبت نشده است.', 'No activity yet.'),
                                style: hintStyle,
                              ),
                            )
                          ]
                        : _logs
                            .take(50)
                            .map((l) => ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.history, size: 15),
                                  title: Text(
                                    '${l['actor_name']}: ${l['action']}',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                  subtitle: Text(
                                    formatAppDate(l['created_at'] as String?,
                                        withTime: true),
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                ))
                            .toList(),
                  ),
                ],
              ],
            ),
          ),
        ),

        // پیشنهاد خودکار @منشن بالای کادر پیام (با پشتیبانی از فلش بالا/پایین و Enter)
        if (isEditable && mentionCandidates.isNotEmpty)
          Container(
            constraints: const BoxConstraints(maxHeight: 160),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: mentionCandidates.length,
              itemBuilder: (_, i) {
                final p = mentionCandidates[i];
                final uname = (p['username'] ?? '').toString();
                final fname = (p['full_name'] ?? '').toString();
                final emailPrefix =
                    (p['email'] ?? '').toString().split('@').first;
                final handle = uname.isNotEmpty
                    ? uname
                    : (fname.isNotEmpty ? fname : emailPrefix);
                final isHighlighted = i ==
                    _mentionHighlightIndex.clamp(
                        0, mentionCandidates.length - 1);
                return ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  tileColor:
                      isHighlighted ? cs.primaryContainer.withAlpha(150) : null,
                  leading: CircleAvatar(
                    radius: 12,
                    child: Text(
                      (fname.isNotEmpty ? fname[0] : '@'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  title: Text(fname.isNotEmpty ? fname : handle,
                      style: const TextStyle(fontSize: 12)),
                  subtitle: Text('@$handle',
                      style: TextStyle(fontSize: 10.5, color: cs.primary)),
                  onTap: () => _insertMention(handle),
                );
              },
            ),
          ),

        // نوار پیش‌نمایش ریپلای بالای کادر پیام
        if (isEditable && _replyingTo != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withAlpha(110),
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: Row(
              children: [
                Icon(Icons.reply_rounded, size: 16, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${tr('در پاسخ به', 'Replying to')} ${_replyingTo!['author_name'] ?? ''}',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: cs.primary),
                      ),
                      Text(
                        (_replyingTo!['content'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => setState(() => _replyingTo = null),
                ),
              ],
            ),
          ),

        if (isEditable)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: commentCtrl,
                    focusNode: _commentFocusNode,
                    style: const TextStyle(fontSize: 12.5),
                    onSubmitted: (_) => _addComment(task),
                    decoration: InputDecoration(
                      hintText: _replyingTo != null
                          ? tr('نوشتن پاسخ...', 'Write a reply...')
                          : tr('نوشتن پیام... (برای منشن @ بزنید)',
                              'Write a comment... (@ to mention)'),
                      hintStyle: hintStyle,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: () => _addComment(task),
                  icon: const Icon(Icons.send_rounded, size: 18),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
