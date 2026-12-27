part of 'home_screen.dart';

extension _HomeScreenUI on _HomeScreenState {
  Widget _buildSidebar({bool closeDrawerOnTap = false}) {
    final cs = Theme.of(context).colorScheme;

    Widget buildListRow(JsonRow list, int flatIndex) {
      final lid = list['id'] as String;
      final isSel = !listSelectionMode && selectedListId == lid;
      final isChecked = listSelectionMode && selectedListIds.contains(lid);
      final openInList = _listOpenCounts[lid] ?? 0;
      final customColorVal = appSettings.listColors[lid];
      final iconColor =
          customColorVal != null ? Color(customColorVal) : cs.primary;

      final tile = GestureDetector(
        onSecondaryTapDown: (d) =>
            _showListContextMenu(d.globalPosition, list),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: isChecked
                ? cs.secondaryContainer
                : (isSel ? cs.primaryContainer : Colors.transparent),
            borderRadius: BorderRadius.circular(10),
            border: isChecked
                ? Border.all(color: cs.primary, width: 1.5)
                : null,
          ),
          child: ListTile(
            dense: true,
            leading: listSelectionMode
                ? Checkbox(
                    visualDensity: VisualDensity.compact,
                    value: isChecked,
                    onChanged: (_) =>
                        _toggleListSelection(lid, index: flatIndex),
                  )
                : Icon(Icons.list_alt_rounded, color: iconColor, size: 20),
            title: Text(
              list['title'] as String,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isSel ? cs.onPrimaryContainer : cs.onSurface,
                fontWeight:
                    (isSel || isChecked) ? FontWeight.bold : FontWeight.normal,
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
                          final box = context.findRenderObject() as RenderBox?;
                          final pos = box != null
                              ? box.localToGlobal(const Offset(120, 260))
                              : const Offset(120, 260);
                          _showListContextMenu(pos, list);
                        },
                      ),
                    ],
                  ),
            onLongPress: () => _toggleListSelection(lid, index: flatIndex),
            onTap: () {
              final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed;
              final isShift = HardwareKeyboard.instance.isShiftPressed;
              if (listSelectionMode || isCtrl || isShift) {
                _toggleListSelection(lid, index: flatIndex);
                return;
              }
              _selectList(lid);
              if (closeDrawerOnTap) Navigator.pop(context);
            },
          ),
        ),
      );

      if (listSelectionMode) return tile;

      // امکان درگ کردن لیست به داخل یا بیرون فولدرها
      return LongPressDraggable<String>(
        data: lid,
        delay: kIsWeb
            ? const Duration(milliseconds: 180)
            : const Duration(milliseconds: 400),
        feedback: Material(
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
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: tile),
        child: tile,
      );
    }

    final uncategorizedLists = lists
        .where((l) => !appSettings.personalFolders
            .contains(appSettings.listToFolder[l['id']]))
        .toList();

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
                            '${myUsername.isNotEmpty ? '@$myUsername' : currentUserEmail}${currentUserShortId.isNotEmpty ? ' • ID: $currentUserShortId' : ''}',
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
              count: _countOverdue,
              countColor: Colors.red.shade700,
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
            _smartTile(
              icon: Icons.support_agent_rounded,
              color: const Color(0xFF16A34A),
              title: isTicketStaff
                  ? tr('مدیریت تیکت‌ها', 'Support Panel')
                  : tr('پشتیبانی و تیکت‌ها', 'Support & Tickets'),
              selected: false,
              onTap: () {
                if (closeDrawerOnTap) Navigator.pop(context);
                _openTicketsScreen();
              },
            ),
            const Divider(height: 12),
            DragTarget<String>(
              onWillAcceptWithDetails: (d) =>
                  appSettings.listToFolder[d.data] != null,
              onAcceptWithDetails: (d) async {
                await appSettings.assignListFolder(d.data, null);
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
                              _updateState(() {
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
                                ? tr('رها کنید تا از فولدر خارج شود',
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
                                  _updateState(() => listSelectionMode = true),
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
                          return DragTarget<String>(
                            onWillAcceptWithDetails: (d) =>
                                appSettings.listToFolder[d.data] != folderName,
                            onAcceptWithDetails: (d) async {
                              await appSettings.assignListFolder(
                                  d.data, folderName);
                              _showMsg(tr(
                                'لیست به فولدر «$folderName» منتقل شد.',
                                'Moved list to "$folderName".',
                              ));
                            },
                            builder: (ctx, cand, _) => Container(
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: cand.isNotEmpty
                                    ? cs.primary.withAlpha(35)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: cand.isNotEmpty
                                    ? Border.all(color: cs.primary, width: 1.5)
                                    : null,
                              ),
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
                                children: folderLists
                                    .map((l) =>
                                        buildListRow(l, lists.indexOf(l)))
                                    .toList(),
                              ),
                            ),
                          );
                        }),
                        ...uncategorizedLists
                            .map((l) => buildListRow(l, lists.indexOf(l))),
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
    Color? countColor,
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
                style: TextStyle(
                  fontSize: 12,
                  color: countColor ?? cs.onSurfaceVariant,
                  fontWeight:
                      countColor != null ? FontWeight.bold : FontWeight.normal,
                ),
              )
            : null,
        onTap: onTap,
      ),
    );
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
    final orderedForShift = [...activeTasks, ...doneTasks];

    final canAddHere = selectedListId == null || _canEditList(selectedListId);
    final currentListObj = selectedListId != null
        ? lists.where((l) => l['id'] == selectedListId).firstOrNull
        : null;

    final allActiveSelected = activeTasks.isNotEmpty &&
        activeTasks.every((t) => selectedTaskIds.contains(t['id']));
    final allDoneSelected = doneTasks.isNotEmpty &&
        doneTasks.every((t) => selectedTaskIds.contains(t['id']));

    final innerContent = Column(
      children: [
        if (isDesktop)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: cs.outlineVariant)),
            ),
            child: Row(
              children: [
                Icon(
                  selectedListId != null
                      ? Icons.list_alt_rounded
                      : Icons.inbox_rounded,
                  color: cs.primary,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: (isEditingListTitle && currentListObj != null)
                      ? Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: listTitleEditCtrl,
                                autofocus: true,
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.bold),
                                decoration: InputDecoration(
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onSubmitted: (_) =>
                                    _commitInlineListRename(currentListObj),
                              ),
                            ),
                            IconButton(
                              tooltip: tr('ذخیره', 'Save'),
                              icon: const Icon(Icons.check_rounded,
                                  color: Color(0xFF16A34A)),
                              onPressed: () =>
                                  _commitInlineListRename(currentListObj),
                            ),
                            IconButton(
                              tooltip: tr('انصراف', 'Cancel'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: _cancelInlineListRename,
                            ),
                          ],
                        )
                      : InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: (currentListObj != null &&
                                  _isOwnerOfList(selectedListId!))
                              ? () => _startInlineListRename(currentListObj)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 4),
                            child: Text(
                              _getHeaderTitle(),
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                ),
                if (!isEditingListTitle &&
                    currentListObj != null &&
                    _isOwnerOfList(selectedListId!))
                  IconButton(
                    tooltip: tr('تغییر نام لیست', 'Rename list'),
                    icon: const Icon(Icons.drive_file_rename_outline, size: 20),
                    onPressed: () => _startInlineListRename(currentListObj),
                  ),
                if (selectedListId != null)
                  TextButton.icon(
                    onPressed: _showMembersDialog,
                    icon: const Icon(Icons.group_add_outlined, size: 18),
                    label: Text(
                      '${tr('اعضا', 'Members')} (${toPersianDigits(currentListMembers.length.toString())})',
                    ),
                  ),
                IconButton(
                  tooltip: tr('انتخاب چندتایی', 'Multi-select'),
                  icon: Icon(
                    Icons.checklist_rtl_rounded,
                    color: selectionMode ? cs.primary : null,
                  ),
                  onPressed: () {
                    if (selectionMode) {
                      _exitSelectionMode();
                    } else {
                      _updateState(() => selectionMode = true);
                    }
                  },
                ),
                PopupMenuButton<String>(
                  tooltip: tr('مرتب‌سازی', 'Sort'),
                  icon: const Icon(Icons.sort_rounded),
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
                    label: Text(tr('همه کارها', 'All Tasks')),
                    selected: starredListFilterId == null,
                    onSelected: (_) =>
                        _updateState(() => starredListFilterId = null),
                  ),
                ),
                ...lists.map((l) => Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: FilterChip(
                        label: Text(l['title'] as String),
                        selected: starredListFilterId == l['id'],
                        onSelected: (_) => _updateState(
                            () => starredListFilterId = l['id'] as String),
                      ),
                    )),
              ],
            ),
          ),
        if (selectedListId == null && smartFilter == 'overdue')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: FilterChip(
                          label: Text(tr('همه کارها', 'All Tasks')),
                          selected: overdueListFilterId == null,
                          onSelected: (_) =>
                              _updateState(() => overdueListFilterId = null),
                        ),
                      ),
                      ...lists.map((l) => Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: FilterChip(
                              label: Text(l['title'] as String),
                              selected: overdueListFilterId == l['id'],
                              onSelected: (_) => _updateState(() =>
                                  overdueListFilterId = l['id'] as String),
                            ),
                          )),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    ActionChip(
                      avatar: Icon(
                        overdueNewestFirst
                            ? Icons.arrow_downward_rounded
                            : Icons.arrow_upward_rounded,
                        size: 16,
                        color: cs.primary,
                      ),
                      label: Text(
                        overdueNewestFirst
                            ? tr('ترتیب: جدیدترین به قدیمی‌ترین',
                                'Sort: Newest to Oldest')
                            : tr('ترتیب: قدیمی‌ترین به جدیدترین',
                                'Sort: Oldest to Newest'),
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () => _updateState(
                          () => overdueNewestFirst = !overdueNewestFirst),
                    ),
                  ],
                ),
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
                                _updateState(() => quickAddTargetListId = v),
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
                        tr('هیچ کاری در این بخش وجود ندارد.', 'No tasks here.'),
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 84),
                      children: [
                        if (activeTasks.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 4),
                            child: Row(
                              children: [
                                Text(
                                  '${tr('تیک‌نخورده‌ها', 'Open')} (${toPersianDigits(activeTasks.length.toString())})',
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
                                  onPressed: () =>
                                      _selectTaskGroup(activeTasks),
                                  icon: Icon(
                                    allActiveSelected
                                        ? Icons.deselect_rounded
                                        : Icons.select_all_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    allActiveSelected
                                        ? tr('لغو انتخاب همه', 'Deselect all')
                                        : tr('انتخاب همه تیک‌نخورده‌ها',
                                            'Select all open'),
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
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
                                  flatIndex: index,
                                  orderedForShift: orderedForShift,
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
                                  onTap: () => _updateState(() =>
                                      showCompletedTasks = !showCompletedTasks),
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
                                          '${tr('تیک‌خورده‌ها (انجام‌شده)', 'Completed')} (${toPersianDigits(doneTasks.length.toString())})',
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
                                  onPressed: () {
                                    if (!showCompletedTasks) {
                                      _updateState(
                                          () => showCompletedTasks = true);
                                    }
                                    _selectTaskGroup(doneTasks);
                                  },
                                  icon: Icon(
                                    allDoneSelected
                                        ? Icons.deselect_rounded
                                        : Icons.select_all_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    allDoneSelected
                                        ? tr('لغو انتخاب همه', 'Deselect all')
                                        : tr('انتخاب همه تیک‌خورده‌ها',
                                            'Select all completed'),
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (showCompletedTasks)
                            ...List.generate(
                              doneTasks.length,
                              (i) => _taskCard(
                                doneTasks[i],
                                isDesktop,
                                subtasksByTask[doneTasks[i]['id']] ?? [],
                                listTitleMap,
                                allTags,
                                flatIndex: activeTasks.length + i,
                                orderedForShift: orderedForShift,
                              ),
                            ),
                        ],
                      ],
                    ),
        ),
      ],
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (selectedTaskId != null) {
          _updateState(() => selectedTaskId = null);
        }
      },
      child: Container(
        color: cs.surfaceContainerLow,
        padding: isDesktop ? const EdgeInsets.all(12) : EdgeInsets.zero,
        child: isDesktop
            ? Material(
                elevation: 1.5,
                color: cs.surfaceContainerLowest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: cs.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: innerContent,
              )
            : innerContent,
      ),
    );
  }

  Widget _taskCard(
    JsonRow task,
    bool isDesktop,
    List<JsonRow> subs,
    Map<String, String> listTitleMap,
    List<String> allTags, {
    int? reorderIndex,
    required int flatIndex,
    required List<JsonRow> orderedForShift,
  }) {
    final cs = Theme.of(context).colorScheme;
    final taskId = task['id'] as String;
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
    final assigneesLabel = assigneeNames.where((e) => e.isNotEmpty).join('، ');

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

    return GestureDetector(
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
              if (reorderIndex != null && !selectionMode && canEdit)
                ReorderableDragStartListener(
                  index: reorderIndex,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Icon(Icons.drag_indicator_rounded,
                        size: 18, color: cs.onSurfaceVariant.withAlpha(160)),
                  ),
                ),
              if (selectionMode)
                Checkbox(
                  visualDensity: VisualDensity.compact,
                  value: isMultiSelected,
                  onChanged: (_) => _toggleTaskSelection(
                    taskId,
                    index: flatIndex,
                    orderedList: orderedForShift,
                  ),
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
                            if (mounted) {
                              await promptCleanupTaskAttachmentsOnComplete(
                                context,
                                taskId: taskId,
                                actorName: currentUserName,
                                onStorageChanged: _refreshStorage,
                              );
                            }
                          }
                          await _refreshTasks();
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
                          await _refreshTasks();
                        }
                      : null,
                ),
          onLongPress: () => _toggleTaskSelection(
            taskId,
            index: flatIndex,
            orderedList: orderedForShift,
          ),
          onTap: () {
            final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                HardwareKeyboard.instance.isMetaPressed;
            final isShift = HardwareKeyboard.instance.isShiftPressed;
            if (selectionMode || isCtrl || isShift) {
              _toggleTaskSelection(
                taskId,
                index: flatIndex,
                orderedList: orderedForShift,
              );
              return;
            }
            _openTaskById(taskId, allTags);
          },
        ),
      ),
    );
  }

  Widget _buildHomeScaffold(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 920;
    final cs = Theme.of(context).colorScheme;

    final allTags = _visibleTasks
        .expand((t) => List<String>.from((t['tags'] as List?) ?? []))
        .toSet()
        .toList();

    final subtasksByTask = <String, List<JsonRow>>{};
    for (final s in _visibleSubtasks) {
      final tid = s['task_id'] as String;
      subtasksByTask.putIfAbsent(tid, () => []).add(s);
    }

    final filteredTasks = _getFilteredTasks(subtasksByTask);
    final selectedTaskListId = selectedTaskId != null
        ? _visibleTasks
            .where((t) => t['id'] == selectedTaskId)
            .map((t) => t['list_id'] as String?)
            .firstOrNull
        : null;
    final currentListObj = selectedListId != null
        ? lists.where((l) => l['id'] == selectedListId).firstOrNull
        : null;

    final notifBellButton = IconButton(
      tooltip: tr('اعلان‌ها', 'Notifications'),
      onPressed: () => _showNotificationsDialog(allTags),
      icon: Badge(
        isLabelVisible: _unreadNotifCount > 0,
        label: Text(toPersianDigits(_unreadNotifCount.toString())),
        child: const Icon(Icons.notifications_outlined),
      ),
    );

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
                    _updateState(() {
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
              title: isSearching
                  ? TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      style: TextStyle(color: cs.onPrimary),
                      decoration: InputDecoration(
                        hintText: tr('جستجو در کارها، یادداشت‌ها و تگ‌ها...',
                            'Search...'),
                        hintStyle:
                            TextStyle(color: cs.onPrimary.withAlpha(180)),
                        border: InputBorder.none,
                      ),
                      onChanged: (v) => _updateState(() => searchQuery = v),
                    )
                  : isDesktop
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            HaLogoBadge(size: 28),
                            SizedBox(width: 10),
                            Text(
                              'H.A. Tasks',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 18),
                            ),
                          ],
                        )
                      : (isEditingListTitle && currentListObj != null)
                          ? Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: listTitleEditCtrl,
                                    autofocus: true,
                                    style: TextStyle(
                                        color: cs.onPrimary, fontSize: 15),
                                    cursorColor: cs.onPrimary,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 6),
                                      enabledBorder: UnderlineInputBorder(
                                        borderSide:
                                            BorderSide(color: cs.onPrimary),
                                      ),
                                      focusedBorder: UnderlineInputBorder(
                                        borderSide: BorderSide(
                                            color: cs.onPrimary, width: 2),
                                      ),
                                    ),
                                    onSubmitted: (_) =>
                                        _commitInlineListRename(currentListObj),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(Icons.check_rounded,
                                      color: cs.onPrimary, size: 20),
                                  onPressed: () =>
                                      _commitInlineListRename(currentListObj),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(Icons.close_rounded,
                                      color: cs.onPrimary, size: 20),
                                  onPressed: _cancelInlineListRename,
                                ),
                              ],
                            )
                          : InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: (currentListObj != null &&
                                      _isOwnerOfList(selectedListId!))
                                  ? () => _startInlineListRename(currentListObj)
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 4, horizontal: 2),
                                child: Text(
                                  _getHeaderTitle(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ),
              actions: [
                if (isSearching)
                  IconButton(
                    tooltip: tr('بستن جستجو', 'Close search'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _updateState(() {
                        isSearching = false;
                        searchCtrl.clear();
                        searchQuery = '';
                      });
                    },
                  )
                else if (isDesktop) ...[
                  IconButton(
                    tooltip: tr('جستجو', 'Search'),
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => _updateState(() => isSearching = true),
                  ),
                  notifBellButton,
                  const SizedBox(width: 6),
                ] else ...[
                  notifBellButton,
                  PopupMenuButton<String>(
                    tooltip: tr('گزینه‌های بیشتر', 'More options'),
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (action) {
                      if (action == 'search') {
                        _updateState(() => isSearching = true);
                      } else if (action == 'rename' && currentListObj != null) {
                        _renameListDialog(currentListObj);
                      } else if (action == 'members') {
                        _showMembersDialog();
                      } else if (action == 'select') {
                        _updateState(() => selectionMode = true);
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
                                  ('manual',
                                      tr('ترتیب دستی (درگ)', 'Manual Order')),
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
                          value: 'rename',
                          child: Row(
                            children: [
                              const Icon(Icons.drive_file_rename_outline,
                                  size: 20),
                              const SizedBox(width: 10),
                              Text(tr('تغییر نام لیست', 'Rename List')),
                            ],
                          ),
                        ),
                      if (selectedListId != null)
                        PopupMenuItem(
                          value: 'members',
                          child: Row(
                            children: [
                              const Icon(Icons.group_add_outlined, size: 20),
                              const SizedBox(width: 10),
                              Text(
                                '${tr('اعضای لیست', 'List Members')} (${toPersianDigits(currentListMembers.length.toString())})',
                              ),
                            ],
                          ),
                        ),
                      PopupMenuItem(
                        value: 'select',
                        child: Row(
                          children: [
                            const Icon(Icons.checklist_rtl_rounded, size: 20),
                            const SizedBox(width: 10),
                            Text(tr('انتخاب چندتایی', 'Multi-select')),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'sort',
                        child: Row(
                          children: [
                            const Icon(Icons.sort_rounded, size: 20),
                            const SizedBox(width: 10),
                            Text(tr('مرتب‌سازی', 'Sort')),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
      drawer: isDesktop
          ? null
          : Drawer(
              child: _buildSidebar(closeDrawerOnTap: true),
            ),
      floatingActionButton:
          (selectionMode || (isDesktop && selectedTaskId != null))
              ? null
              : FloatingActionButton.extended(
                  onPressed: _showQuickAddTaskDialog,
                  icon: const Icon(Icons.add_task_rounded),
                  label: Text(tr('کار جدید', 'New Task')),
                ),
      body: isDesktop
          ? Row(
              children: [
                SizedBox(
                  width: 280,
                  child: _buildSidebar(),
                ),
                VerticalDivider(width: 1, color: cs.outlineVariant),
                Expanded(
                  flex: 3,
                  child: _buildTasksPane(
                    true,
                    filteredTasks,
                    subtasksByTask,
                    allTags,
                  ),
                ),
                if (selectedTaskId != null)
                  Container(
                    width: 420,
                    margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: TaskDetailPanel(
                      key: ValueKey(selectedTaskId),
                      taskId: selectedTaskId!,
                      profilesMap: profilesMap,
                      existingTags: allTags,
                      canEdit: _canEditList(selectedTaskListId),
                      onStorageChanged: _refreshStorage,
                      onTaskChanged: _refreshTasks,
                      onClose: () => _updateState(() => selectedTaskId = null),
                      onDeleted: () {
                        _updateState(() => selectedTaskId = null);
                        _refreshTasks();
                      },
                    ),
                  ),
              ],
            )
          : _buildTasksPane(
              false,
              filteredTasks,
              subtasksByTask,
              allTags,
            ),
    );
  }
}
