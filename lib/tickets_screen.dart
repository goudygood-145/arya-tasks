import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';

const int _maxTicketImageBytes = 2 * 1024 * 1024; // حداکثر ۲ مگابایت

String ticketCategoryLabel(String cat) {
  switch (cat) {
    case 'technical':
      return tr('فنی', 'Technical');
    case 'billing':
      return tr('مالی و اشتراک', 'Billing & Plan');
    case 'bug':
      return tr('گزارش خطا', 'Bug Report');
    case 'suggestion':
      return tr('پیشنهاد', 'Suggestion');
    case 'criticism':
      return tr('انتقاد', 'Feedback / Criticism');
    default:
      return cat;
  }
}

String ticketPriorityLabel(String p) {
  switch (p) {
    case 'low':
      return tr('کم', 'Low');
    case 'high':
      return tr('زیاد', 'High');
    default:
      return tr('معمولی', 'Normal');
  }
}

Color ticketPriorityColor(String p) {
  switch (p) {
    case 'high':
      return Colors.red;
    case 'low':
      return Colors.blueGrey;
    default:
      return Colors.orange;
  }
}

String ticketStatusLabel(String s) {
  switch (s) {
    case 'open':
      return tr('باز', 'Open');
    case 'in_progress':
      return tr('در حال بررسی', 'In Progress');
    case 'answered':
      return tr('پاسخ داده‌شده', 'Answered');
    case 'closed':
      return tr('بسته‌شده', 'Closed');
    default:
      return s;
  }
}

Color ticketStatusColor(String s) {
  switch (s) {
    case 'open':
      return Colors.orange;
    case 'in_progress':
      return Colors.blue;
    case 'answered':
      return const Color(0xFF16A34A);
    case 'closed':
      return Colors.grey;
    default:
      return Colors.grey;
  }
}

String ticketDepartmentLabel(String dep) {
  switch (dep) {
    case 'technical':
      return tr('واحد فنی', 'Technical Team');
    case 'billing':
      return tr('واحد مالی', 'Billing Team');
    case 'management':
      return tr('مدیریت', 'Management');
    default:
      return tr('پشتیبانی عمومی', 'General Support');
  }
}

class TicketsScreen extends StatefulWidget {
  final bool isStaff;
  final String currentUserName;
  final String currentUserEmail;
  final String currentUserShortId;

  const TicketsScreen({
    super.key,
    required this.isStaff,
    required this.currentUserName,
    required this.currentUserEmail,
    required this.currentUserShortId,
  });

  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> {
  List<JsonRow> _tickets = [];
  bool _loading = true;
  String _statusFilter = 'all';
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();

  String get _currentUid => supabase.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initLoad() async {
    if (widget.isStaff) {
      try {
        await supabase.rpc('auto_close_stale_tickets');
      } catch (_) {}
    }
    await _loadTickets();
  }

  Future<void> _loadTickets() async {
    setState(() => _loading = true);
    try {
      final rows = await supabase
          .from('support_tickets')
          .select()
          .order('last_reply_at', ascending: false)
          .limit(200);
      if (mounted) {
        setState(() {
          _tickets = List<JsonRow>.from(rows);
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _showNewTicketDialog() async {
    final subjectCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    String category = 'technical';
    String priority = 'normal';
    XFile? pickedFile;
    Uint8List? pickedBytes;
    bool submitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
          title: Row(
            children: [
              const Icon(Icons.support_agent_rounded, color: Color(0xFF16A34A)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tr('ثبت تیکت پشتیبانی جدید', 'New Support Ticket')),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: category,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('دسته‌بندی موضوع', 'Category'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: ['technical', 'billing', 'bug', 'suggestion', 'criticism']
                              .map((c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(ticketCategoryLabel(c),
                                        style: const TextStyle(fontSize: 13)),
                                  ))
                              .toList(),
                          onChanged: (v) => setD(() => category = v!),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: priority,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('اولویت', 'Priority'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: ['low', 'normal', 'high']
                              .map((p) => DropdownMenuItem(
                                    value: p,
                                    child: Text(
                                      ticketPriorityLabel(p),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: ticketPriorityColor(p),
                                        fontWeight: p == 'high'
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) => setD(() => priority = v!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: subjectCtrl,
                    decoration: InputDecoration(
                      labelText: tr('عنوان تیکت', 'Subject'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: msgCtrl,
                    maxLines: 5,
                    minLines: 3,
                    decoration: InputDecoration(
                      labelText: tr('شرح کامل مشکل یا درخواست', 'Message'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: submitting
                            ? null
                            : () async {
                                final file = await openFile(
                                  acceptedTypeGroups: [
                                    const XTypeGroup(
                                      label: 'Images',
                                      extensions: ['png', 'jpg', 'jpeg', 'webp'],
                                    ),
                                  ],
                                );
                                if (file == null) return;
                                final bytes = await file.readAsBytes();
                                if (bytes.length > _maxTicketImageBytes) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(tr(
                                          'حداکثر حجم اسکرین‌شات ۲ مگابایت است.',
                                          'Max screenshot size is 2 MB.',
                                        )),
                                      ),
                                    );
                                  }
                                  return;
                                }
                                setD(() {
                                  pickedFile = file;
                                  pickedBytes = bytes;
                                });
                              },
                        icon: const Icon(Icons.image_outlined, size: 18),
                        label: Text(
                          pickedFile == null
                              ? tr('پیوست اسکرین‌شات (اختیاری)', 'Attach Screenshot')
                              : tr('تغییر تصویر', 'Change Image'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      if (pickedFile != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            pickedFile!.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () => setD(() {
                            pickedFile = null;
                            pickedBytes = null;
                          }),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: Text(tr('انصراف', 'Cancel')),
            ),
            FilledButton.icon(
              onPressed: submitting
                  ? null
                  : () async {
                      final subj = subjectCtrl.text.trim();
                      final body = msgCtrl.text.trim();
                      if (subj.isEmpty || body.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(tr(
                              'لطفاً عنوان و شرح تیکت را وارد کنید.',
                              'Please enter subject and message.',
                            )),
                          ),
                        );
                        return;
                      }
                      setD(() => submitting = true);
                      try {
                        final ticket = await supabase
                            .from('support_tickets')
                            .insert({
                              'user_id': _currentUid,
                              'user_name': widget.currentUserName,
                              'user_email': widget.currentUserEmail,
                              'user_short_id': widget.currentUserShortId,
                              'category': category,
                              'priority': priority,
                              'subject': subj,
                              'status': 'open',
                            })
                            .select()
                            .single();

                        String? attPath;
                        String? attName;
                        if (pickedFile != null && pickedBytes != null) {
                          attPath = buildSafeStoragePath(
                              ticket['id'] as String, pickedFile!.name);
                          attName = pickedFile!.name;
                          await supabase.storage
                              .from('ticket-files')
                              .uploadBinary(attPath, pickedBytes!);
                        }

                        await supabase.from('ticket_messages').insert({
                          'ticket_id': ticket['id'],
                          'sender_id': _currentUid,
                          'sender_name': widget.currentUserName,
                          'is_staff': false,
                          'message': body,
                          'attachment_path': attPath,
                          'attachment_name': attName,
                        });

                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadTickets();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(tr(
                                'تیکت با کد پیگیری ${ticket['ticket_code']} ثبت شد.',
                                'Ticket ${ticket['ticket_code']} submitted.',
                              )),
                            ),
                          );
                        }
                      } catch (e) {
                        setD(() => submitting = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text('$e')));
                        }
                      }
                    },
              icon: submitting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 17),
              label: Text(tr('ارسال تیکت', 'Submit')),
            ),
          ],
        ),
      ),
    );
  }

  List<JsonRow> get _filteredTickets {
    return _tickets.where((t) {
      if (_statusFilter != 'all' && t['status'] != _statusFilter) return false;
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final code = (t['ticket_code'] ?? '').toString().toLowerCase();
        final subj = (t['subject'] ?? '').toString().toLowerCase();
        final email = (t['user_email'] ?? '').toString().toLowerCase();
        final uidShort = (t['user_short_id'] ?? '').toString().toLowerCase();
        final uname = (t['user_name'] ?? '').toString().toLowerCase();
        if (!code.contains(q) &&
            !subj.contains(q) &&
            !email.contains(q) &&
            !uidShort.contains(q) &&
            !uname.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = _filteredTickets;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isStaff
              ? tr('پنل مدیریت تیکت‌ها و پشتیبانی', 'Support Tickets Panel')
              : tr('پشتیبانی و تیکت‌های من', 'My Support Tickets'),
        ),
        actions: [
          IconButton(
            tooltip: tr('بروزرسانی', 'Refresh'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadTickets,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showNewTicketDialog,
        icon: const Icon(Icons.add_comment_outlined),
        label: Text(tr('تیکت جدید', 'New Ticket')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: widget.isStaff
                        ? tr('جستجو با کد تیکت، ایمیل، آی‌دی ۸ کاراکتری یا عنوان...',
                            'Search by code, email, ID, or subject...')
                        : tr('جستجو در تیکت‌ها...', 'Search tickets...'),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final st in [
                        ('all', tr('همه', 'All')),
                        ('open', tr('باز', 'Open')),
                        ('in_progress', tr('در حال بررسی', 'In Progress')),
                        ('answered', tr('پاسخ داده‌شده', 'Answered')),
                        ('closed', tr('بسته‌شده', 'Closed')),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: FilterChip(
                            label: Text(st.$2,
                                style: const TextStyle(fontSize: 12)),
                            selected: _statusFilter == st.$1,
                            onSelected: (_) =>
                                setState(() => _statusFilter = st.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? Center(
                        child: Text(
                          tr('هیچ تیکتی ثبت نشده است.', 'No tickets found.'),
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 84),
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final t = items[i];
                          final st = (t['status'] ?? 'open').toString();
                          final prio = (t['priority'] ?? 'normal').toString();
                          final cat = (t['category'] ?? 'technical').toString();
                          final code = (t['ticket_code'] ?? '').toString();
                          final dep =
                              (t['assigned_department'] ?? '').toString();

                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => TicketDetailScreen(
                                      ticket: t,
                                      isStaff: widget.isStaff,
                                      currentUserName: widget.currentUserName,
                                    ),
                                  ),
                                );
                                await _loadTickets();
                              },
                              title: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: cs.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '#$code',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      (t['subject'] ?? '').toString(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _badge(ticketStatusLabel(st),
                                        ticketStatusColor(st)),
                                    _badge(ticketCategoryLabel(cat),
                                        cs.primary),
                                    _badge(
                                      '${tr('اولویت:', 'Priority:')} ${ticketPriorityLabel(prio)}',
                                      ticketPriorityColor(prio),
                                    ),
                                    if (dep.isNotEmpty)
                                      _badge(ticketDepartmentLabel(dep),
                                          Colors.teal),
                                    if (widget.isStaff)
                                      Text(
                                        '${t['user_name'] ?? ''} (${t['user_email'] ?? ''})',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: cs.onSurfaceVariant),
                                      ),
                                    Text(
                                      formatAppDate(
                                          t['last_reply_at'] as String?,
                                          withTime: true),
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Text(
        text,
        style: TextStyle(
            fontSize: 10.5, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class TicketDetailScreen extends StatefulWidget {
  final JsonRow ticket;
  final bool isStaff;
  final String currentUserName;

  const TicketDetailScreen({
    super.key,
    required this.ticket,
    required this.isStaff,
    required this.currentUserName,
  });

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  late JsonRow _ticket;
  List<JsonRow> _messages = [];
  bool _loading = true;
  bool _sending = false;
  final _replyCtrl = TextEditingController();
  XFile? _pickedFile;
  Uint8List? _pickedBytes;

  String get _currentUid => supabase.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _ticket = JsonRow.from(widget.ticket);
    _loadMessages();
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMessages() async {
    setState(() => _loading = true);
    try {
      final rows = await supabase
          .from('ticket_messages')
          .select()
          .eq('ticket_id', _ticket['id'])
          .order('created_at', ascending: true);
      if (mounted) {
        setState(() {
          _messages = List<JsonRow>.from(rows);
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateTicketField(Map<String, dynamic> patch) async {
    try {
      patch['updated_at'] = DateTime.now().toUtc().toIso8601String();
      await supabase
          .from('support_tickets')
          .update(patch)
          .eq('id', _ticket['id']);
      if (mounted) {
        setState(() => _ticket.addAll(patch));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _sendReply() async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      String? attPath;
      String? attName;
      if (_pickedFile != null && _pickedBytes != null) {
        attPath = buildSafeStoragePath(
            _ticket['id'] as String, _pickedFile!.name);
        attName = _pickedFile!.name;
        await supabase.storage
            .from('ticket-files')
            .uploadBinary(attPath, _pickedBytes!);
      }

      await supabase.from('ticket_messages').insert({
        'ticket_id': _ticket['id'],
        'sender_id': _currentUid,
        'sender_name': widget.currentUserName,
        'is_staff': widget.isStaff,
        'message': text,
        'attachment_path': attPath,
        'attachment_name': attName,
      });

      final newStatus = widget.isStaff ? 'answered' : 'open';
      await _updateTicketField({
        'status': newStatus,
        'last_reply_at': DateTime.now().toUtc().toIso8601String(),
      });

      if (widget.isStaff && _ticket['user_id'] != _currentUid) {
        await sendAppNotification(
          targetUserId: _ticket['user_id'] as String,
          title: tr(
            'پاسخ جدید برای تیکت #${_ticket['ticket_code']}',
            'New reply on ticket #${_ticket['ticket_code']}',
          ),
          body: '${_ticket['subject']}: $text',
        );
      }

      _replyCtrl.clear();
      setState(() {
        _pickedFile = null;
        _pickedBytes = null;
        _sending = false;
      });
      await _loadMessages();
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _openAttachment(String path) async {
    try {
      final url =
          await supabase.storage.from('ticket-files').createSignedUrl(path, 3600);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _cleanupTicketAttachments() async {
    final paths = _messages
        .map((m) => m['attachment_path'] as String?)
        .whereType<String>()
        .where((p) => p.isNotEmpty)
        .toList();
    if (paths.isEmpty) return;
    try {
      await supabase.storage.from('ticket-files').remove(paths);
      await supabase
          .from('ticket_messages')
          .update({'attachment_path': null, 'attachment_name': null})
          .eq('ticket_id', _ticket['id']);
      await _loadMessages();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('فایل‌های پیوست این تیکت پاکسازی شدند.',
                'Ticket attachments cleaned up.')),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final status = (_ticket['status'] ?? 'open').toString();
    final isClosed = status == 'closed';
    final dep = (_ticket['assigned_department'] ?? '').toString();
    final hasAnyAttachment = _messages.any(
        (m) => (m['attachment_path'] ?? '').toString().isNotEmpty);

    return Scaffold(
      appBar: AppBar(
        title: Text('#${_ticket['ticket_code']} • ${_ticket['subject']}'),
        actions: [
          if (widget.isStaff && hasAnyAttachment)
            IconButton(
              tooltip: tr('پاکسازی فایل‌های پیوست تیکت', 'Clean up attachments'),
              icon: const Icon(Icons.cleaning_services_outlined),
              onPressed: _cleanupTicketAttachments,
            ),
        ],
      ),
      body: Column(
        children: [
          // کارت مشخصات کاربر و کنترل‌های پشتیبان
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            color: cs.surfaceContainerHighest.withAlpha(110),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.isStaff) ...[
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${tr('کاربر:', 'User:')} ${_ticket['user_name'] ?? ''}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(
                              text: (_ticket['user_email'] ?? '').toString()));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text(tr('ایمیل کپی شد.', 'Copied.'))),
                          );
                        },
                        child: Text(
                          '${_ticket['user_email'] ?? ''}',
                          style: TextStyle(fontSize: 12, color: cs.primary),
                        ),
                      ),
                      if ((_ticket['user_short_id'] ?? '')
                          .toString()
                          .isNotEmpty)
                        Text(
                          'ID: ${_ticket['user_short_id']}',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      Text(
                        '${tr('طرح:', 'Plan:')} ${tr('رایگان / پایه', 'Free / Base')}',
                        style: TextStyle(
                            fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: status,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('وضعیت تیکت', 'Status'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: ['open', 'in_progress', 'answered', 'closed']
                              .map((s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(ticketStatusLabel(s),
                                        style: const TextStyle(fontSize: 12.5)),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) _updateTicketField({'status': v});
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: ['', 'technical', 'billing', 'management']
                                  .contains(dep)
                              ? dep
                              : '',
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('ارجاع به واحد', 'Department'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: ['', 'technical', 'billing', 'management']
                              .map((d) => DropdownMenuItem(
                                    value: d,
                                    child: Text(ticketDepartmentLabel(d),
                                        style: const TextStyle(fontSize: 12.5)),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              _updateTicketField({'assigned_department': v});
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ] else
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Text(
                        '${tr('دسته:', 'Category:')} ${ticketCategoryLabel((_ticket['category'] ?? '').toString())}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(
                        '${tr('اولویت:', 'Priority:')} ${ticketPriorityLabel((_ticket['priority'] ?? '').toString())}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(
                        '${tr('وضعیت:', 'Status:')} ${ticketStatusLabel(status)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: ticketStatusColor(status),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // لیست پیام‌های تیکت
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.length,
                    itemBuilder: (_, i) {
                      final m = _messages[i];
                      final isStaffMsg = m['is_staff'] == true;
                      final attPath = (m['attachment_path'] ?? '').toString();
                      final attName = (m['attachment_name'] ?? '').toString();

                      return Align(
                        alignment: isStaffMsg
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 520),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isStaffMsg
                                ? cs.primaryContainer
                                : cs.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isStaffMsg
                                  ? cs.primary.withAlpha(90)
                                  : cs.outlineVariant,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isStaffMsg
                                        ? Icons.support_agent_rounded
                                        : Icons.person_outline,
                                    size: 15,
                                    color: cs.primary,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${m['sender_name'] ?? ''}${isStaffMsg ? ' (${tr('پشتیبانی', 'Support')})' : ''}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    formatAppDate(m['created_at'] as String?,
                                        withTime: true),
                                    style: TextStyle(
                                        fontSize: 10.5,
                                        color: cs.onSurfaceVariant),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                (m['message'] ?? '').toString(),
                                style: const TextStyle(
                                    fontSize: 13, height: 1.5),
                              ),
                              if (attPath.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () => _openAttachment(attPath),
                                  icon:
                                      const Icon(Icons.image_outlined, size: 16),
                                  label: Text(
                                    attName.isNotEmpty
                                        ? attName
                                        : tr('مشاهده پیوست', 'View Attachment'),
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // کادر ارسال پاسخ
          if (isClosed && !widget.isStaff)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              color: cs.surfaceContainerHighest,
              child: Text(
                tr('این تیکت بسته شده است. برای موضوع جدید، تیکت جدید ثبت کنید.',
                    'This ticket is closed. Please open a new ticket if needed.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_pickedFile != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.image_outlined, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(_pickedFile!.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () => setState(() {
                              _pickedFile = null;
                              _pickedBytes = null;
                            }),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      IconButton(
                        tooltip: tr('پیوست تصویر (حداکثر ۲ مگابایت)',
                            'Attach image (max 2 MB)'),
                        icon: const Icon(Icons.attach_file_rounded),
                        onPressed: _sending
                            ? null
                            : () async {
                                final file = await openFile(
                                  acceptedTypeGroups: [
                                    const XTypeGroup(
                                      label: 'Images',
                                      extensions: ['png', 'jpg', 'jpeg', 'webp'],
                                    ),
                                  ],
                                );
                                if (file == null) return;
                                final bytes = await file.readAsBytes();
                                if (bytes.length > _maxTicketImageBytes) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(tr(
                                          'حداکثر حجم تصویر ۲ مگابایت است.',
                                          'Max image size is 2 MB.',
                                        )),
                                      ),
                                    );
                                  }
                                  return;
                                }
                                setState(() {
                                  _pickedFile = file;
                                  _pickedBytes = bytes;
                                });
                              },
                      ),
                      Expanded(
                        child: TextField(
                          controller: _replyCtrl,
                          minLines: 1,
                          maxLines: 4,
                          onSubmitted: (_) => _sendReply(),
                          decoration: InputDecoration(
                            hintText: tr('پاسخ خود را بنویسید...',
                                'Write your reply...'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _sending ? null : _sendReply,
                        icon: _sending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.send_rounded, size: 18),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
