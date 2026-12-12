part of 'resident.dart';

bool reviewing(Data t) => t['acceptance_status'] == 'awaiting_acceptance';
bool active(Data t) =>
    ['pending', 'accepted', 'in_progress'].contains(t['status']);
String status(Data t) => reviewing(t)
    ? 'Review repair'
    : t['status'].toString().replaceAll('_', ' ');

enum _AccountAction { edit, signOut }

class Home extends StatefulWidget {
  final ResidentApi api;
  final Data user;
  final Future<void> Function() clear;
  const Home(this.api, this.user, this.clear, {super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> with LiveUpdates<Home> {
  ResidentApi get api => widget.api;
  late Data user = widget.user;
  int tab = 0, previousTab = 0;
  String? operation;
  void select(int next) {
    FocusScope.of(context).unfocus();
    if (next == 4) previousTab = tab;
    setState(() => tab = next);
  }

  bool loading = true, busy = false;
  String search = '', filter = 'All', error = '';
  List<Data> tickets = [], news = [], posts = [], alerts = [];
  Data catalogue = {};
  int revision = 0;
  bool refreshing = false;
  @override
  ResidentApi get updatesApi => api;
  @override
  bool get updatesPaused => busy || refreshing || loading;
  @override
  Future<void> reloadVisibleData() => refresh(background: true);

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh({bool background = false}) async {
    refreshing = true;
    final id = ++revision;
    try {
      final values = await Future.wait<dynamic>([
        api.list('/tickets'),
        api.call('/catalogue'),
        api.list('/announcements'),
        api.list('/forum'),
        api.list('/notifications'),
      ]);
      if (!mounted || id != revision) return;
      setState(() {
        tickets = values[0];
        catalogue = values[1];
        news = values[2];
        posts = values[3];
        alerts = values[4];
        error = '';
      });
    } catch (e) {
      if (background) rethrow;
      if (mounted && id == revision) setState(() => error = e.toString());
    } finally {
      if (mounted && id == revision) {
        refreshing = false;
        if (loading) setState(() => loading = false);
      }
    }
  }

  Future<void> open(int id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Detail(api, id)),
    );
    if (mounted) await refresh();
  }

  Future<void> report() async {
    if (catalogue.isEmpty) {
      await refresh();
      if (!mounted || catalogue.isEmpty) return;
    }
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => Report(api, catalogue, user['id'])),
    );
    if (mounted && id != null) {
      await open(id);
    }
  }

  Future<void> mutate(String path, Data data, {String method = 'POST'}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final action = path.split('/').last;
      operation = switch (action) {
        'hide' => 'Removing message…',
        'report' => 'Sending report…',
        _ => null,
      };
      final work = api.call(path, data: data, method: method);
      if (operation == null) {
        await work;
      } else {
        await foreground(context, work);
      }
      if (!mounted) return;
      if (operation != null) {
        message(context, switch (action) {
          'hide' => 'Message removed',
          _ => 'Sent to management',
        });
      }
      await refresh();
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          operation = null;
        });
      }
    }
  }

  Widget row(Data t) => Card(
    child: InkWell(
      onTap: () => open(t['id']),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  t['ticket_no'],
                  style: secondary.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                statusTag(t),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    t['title'],
                    style: titleStyle.copyWith(fontSize: 17),
                  ),
                ),
                const Icon(Icons.chevron_right, color: muted),
              ],
            ),
            infoLine(
              Icons.place_outlined,
              "Zone ${t['zone']} · ${t['location_desc'] ?? t['category_name']}",
            ),
            if (t['due_at'] != null && active(t))
              infoLine(Icons.schedule, "Due ${localTime(t['due_at'])}"),
          ],
        ),
      ),
    ),
  );
  List<Widget> home() => [
    Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [navy, Color(0xff1f3270)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.apartment_rounded,
                color: Color(0xffa9c6ff),
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Resident services',
                  style: secondary.copyWith(
                    color: const Color(0xffc3d7ff),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            "Hello, ${user['name']}",
            style: titleStyle.copyWith(fontSize: 26, color: Colors.white),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: report,
            icon: const Icon(Icons.add),
            label: const Text('Report an issue'),
          ),
        ],
      ),
    ),
    if (tickets.any(reviewing)) heading('Ready for your review'),
    ...tickets.where(reviewing).map(row),
    Row(
      children: [
        Expanded(child: heading('Active reports')),
        TextButton(
          onPressed: () {
            filter = 'Active';
            search = '';
            select(1);
          },
          child: Text('View all (${tickets.where(active).length})'),
        ),
      ],
    ),
    if (!tickets.any(active))
      emptyView(
        Icons.task_alt,
        'No active reports. Your updates will appear here.',
      ),
    ...tickets.where(active).take(3).map(row),
    heading('Community notices'),
    if (news.isEmpty) emptyView(Icons.campaign_outlined, 'No current notices.'),
    for (final n in news)
      panel([
        Row(
          children: [
            symbol(Icons.campaign_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n['title'], style: titleStyle.copyWith(fontSize: 16)),
                  Text(
                    localTime(n['created_at']),
                    style: secondary.copyWith(fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SelectableText(
          n['body'],
          style: const TextStyle(fontSize: 15, height: 1.45),
        ),
      ]),
  ];
  int searchKey = 0;
  List<Widget> reports() {
    final filtered = tickets.where(
      (t) =>
          "${t['title']} ${t['ticket_no']}".toLowerCase().contains(
            search.toLowerCase(),
          ) &&
          switch (filter) {
            'Active' => active(t),
            'Review' => reviewing(t),
            'Completed' => t['status'] == 'completed',
            'Closed' => ['cancelled', 'rejected'].contains(t['status']),
            _ => true,
          },
    );
    return [
      KeyedSubtree(
        key: ValueKey(searchKey),
        child: field(
          'Search title or number',
          (v) => setState(() => search = v),
          initial: search,
          icon: Icons.search,
          suffix: search.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    setState(() {
                      search = '';
                      searchKey++;
                    });
                  },
                ),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final f in ['All', 'Active', 'Review', 'Completed', 'Closed'])
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: ChoiceChip(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 7,
                  ),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  showCheckmark: false,
                  label: Text(f),
                  selected: filter == f,
                  onSelected: (_) => setState(() => filter = f),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (filtered.isEmpty)
        emptyView(
          Icons.search_off,
          'No reports match this view.',
          action: filter != 'All' || search.isNotEmpty
              ? TextButton(
                  onPressed: () => setState(() {
                    filter = 'All';
                    search = '';
                    searchKey++;
                  }),
                  child: const Text('Reset filters'),
                )
              : null,
        ),
      ...filtered.map(row),
    ];
  }

  Future<void> compose() async {
    String title = '', body = '', topic = 'General', failure = '';
    bool sending = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(
        builder: (context, update) {
          return PopScope(
            canPop: !sending,
            child: AlertDialog(
              title: const Text('New discussion'),
              scrollable: true,
              content: SizedBox(
                width: 420,
                child: AbsorbPointer(
                  absorbing: sending,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PopupMenuButton<String>(
                        tooltip: 'Choose topic',
                        position: PopupMenuPosition.under,
                        offset: const Offset(0, 6),
                        color: Colors.white,
                        surfaceTintColor: Colors.transparent,
                        elevation: 0,
                        shadowColor: Colors.transparent,
                        shape: cardShape,
                        popUpAnimationStyle: reduced(context)
                            ? AnimationStyle.noAnimation
                            : null,
                        constraints: BoxConstraints.tightFor(
                          width: math.min(
                            420,
                            math.max(
                              100,
                              MediaQuery.sizeOf(context).width - 80,
                            ),
                          ),
                        ),
                        onSelected: (v) => update(() => topic = v),
                        itemBuilder: (_) => [
                          for (final t in [
                            'General',
                            'Safety',
                            'Lost and found',
                            'Suggestion',
                          ])
                            PopupMenuItem(
                              value: t,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: topic == t ? blue : Colors.white,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  t,
                                  style: TextStyle(
                                    color: topic == t ? Colors.white : muted,
                                    fontWeight: topic == t
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                            ),
                        ],
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Topic',
                            suffixIcon: Icon(Icons.arrow_drop_down),
                          ),
                          child: Text(topic, style: secondary),
                        ),
                      ),
                      const SizedBox(height: 16),
                      field(
                        'Title',
                        (v) => update(() => title = v),
                        limit: 140,
                      ),
                      field(
                        'Message',
                        (v) => update(() => body = v),
                        lines: 4,
                        limit: 3000,
                      ),
                      if (sending)
                        LinearProgressIndicator(
                          value: reduced(context) ? 0 : null,
                          semanticsLabel: 'Posting discussion',
                        ),
                      if (failure.isNotEmpty) problem(failure),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: sending ? null : () => Navigator.pop(c),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed:
                      sending || title.trim().isEmpty || body.trim().isEmpty
                      ? null
                      : () async {
                          update(() {
                            sending = true;
                            failure = '';
                          });
                          try {
                            await foreground(
                              context,
                              api.call(
                                '/forum',
                                data: {
                                  'title': title,
                                  'body': body,
                                  'topic': topic,
                                },
                              ),
                            );
                            if (!c.mounted) return;
                            Navigator.pop(c);
                            if (mounted) {
                              message(this.context, 'Discussion posted');
                              await refresh();
                            }
                          } catch (e) {
                            if (c.mounted) {
                              update(() {
                                sending = false;
                                failure = e.toString();
                              });
                            }
                          }
                        },
                  child: Text(sending ? 'Posting…' : 'Post'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> reply(Data post) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      isDismissible: false,
      backgroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ReplySheet(
        post,
        user,
        posts
            .where((x) => x['parent'] == post['id'])
            .toList()
            .reversed
            .toList(),
        api,
      ),
    );
    if (mounted && sent == true) {
      message(context, 'Reply sent');
      await refresh();
    }
  }

  List<Widget> forum() => [
    FilledButton.icon(
      style: largeAction,
      onPressed: compose,
      icon: const Icon(Icons.edit_outlined),
      label: const Text('New discussion'),
    ),
    const SizedBox(height: 16),
    if (posts.isEmpty) const Text('Start the first discussion.'),
    for (final p in posts.where((p) => p['parent'] == null))
      panel([
        Row(
          children: [
            symbol(Icons.forum_outlined),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("${p['name']} · ${p['topic']}", style: actionText),
                  Text(localTime(p['created_at']), style: secondary),
                ],
              ),
            ),
          ],
        ),
        heading(p['title']),
        Text(p['body'], style: const TextStyle(fontSize: 17, height: 1.5)),
        const Divider(),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton.icon(
              style: forumAction,
              onPressed: busy
                  ? null
                  : () => mutate("/forum/${p['id']}/like", {}),
              icon: Icon(
                p['liked'] == 1 ? Icons.favorite : Icons.favorite_border,
              ),
              label: Text("${p['likes']}"),
            ),
            TextButton.icon(
              style: forumAction,
              onPressed: busy ? null : () => reply(p),
              icon: const Icon(Icons.chat_bubble_outline, size: 22),
              label: const Text('Reply'),
            ),
            moderation(p),
          ],
        ),
        const SizedBox(height: 8),
        for (final reply
            in posts.where((x) => x['parent'] == p['id']).toList().reversed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(reply['name'], style: actionText),
            subtitle: Text(
              reply['body'],
              style: secondary.copyWith(fontSize: 16),
            ),
            trailing: moderation(reply),
          ),
      ]),
  ];
  Widget moderation(Data p) {
    final own = p['author'] == user['id'];
    final label = own ? 'Remove' : 'Flag';
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: actionText,
        foregroundColor: own ? danger : muted,
        backgroundColor: canvas,
      ),
      onPressed: busy
          ? null
          : () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  scrollable: true,
                  title: Text(
                    own
                        ? 'Remove this message?'
                        : 'Report this message to management?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: danger),
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(label),
                    ),
                  ],
                ),
              );
              if (ok == true && mounted) {
                await mutate("/forum/${p['id']}/${own ? 'hide' : 'report'}", {
                  'reason': 'Author removed',
                });
              }
            },
      child: Text(label),
    );
  }

  Future<void> editProfile() async {
    final updated = await Navigator.push<Data>(
      context,
      MaterialPageRoute(builder: (_) => _EditProfile(api, user)),
    );
    if (!mounted || updated == null) return;
    setState(() => user = updated);
    message(context, 'Profile updated');
    await refresh();
  }

  Future<void> signOut() async {
    setState(() {
      busy = true;
      operation = 'Signing out…';
    });
    try {
      await foreground(context, api.call('/auth/logout', data: {}));
    } catch (e) {
      if (mounted) {
        message(
          context,
          'Signed out locally. The server session may remain active.',
          warning: true,
        );
      }
    }
    if (mounted) await widget.clear();
  }

  Widget profileMenu() => PopupMenuButton<_AccountAction>(
    enabled: !busy,
    tooltip: 'Profile',
    position: PopupMenuPosition.under,
    offset: const Offset(-8, 6),
    elevation: 0,
    shadowColor: Colors.transparent,
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: cardShape,
    constraints: const BoxConstraints.tightFor(width: 288),
    popUpAnimationStyle: reduced(context) ? AnimationStyle.noAnimation : null,
    onSelected: (action) {
      if (action == _AccountAction.edit) {
        editProfile();
      } else {
        signOut();
      }
    },
    itemBuilder: (_) => [
      PopupMenuItem(
        enabled: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              _avatar(user['name']),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user['name'],
                      style: titleStyle.copyWith(fontSize: 18),
                    ),
                    Text(user['email'], style: secondary),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const PopupMenuDivider(),
      for (final action in _AccountAction.values)
        PopupMenuItem(
          value: action,
          height: 56,
          child: Row(
            children: [
              Icon(
                action == _AccountAction.edit
                    ? Icons.edit_outlined
                    : Icons.logout_rounded,
                color: action == _AccountAction.edit ? blue : danger,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  action == _AccountAction.edit ? 'Edit profile' : 'Sign out',
                  style: actionText.copyWith(
                    color: action == _AccountAction.edit ? ink : danger,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
      child: _avatar(user['name']),
    ),
  );

  List<Widget> inbox() => [
    if (alerts.isEmpty) emptyView(Icons.inbox_outlined, 'Your inbox is empty.'),
    for (final a in alerts)
      Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 6,
          ),
          leading: symbol(
            a['seen'] == 1 ? Icons.drafts_outlined : Icons.markunread,
            color: a['seen'] == 1 ? muted : blue,
          ),
          title: Text(
            a['message'],
            style: TextStyle(
              fontWeight: a['seen'] == 1 ? FontWeight.normal : FontWeight.bold,
            ),
          ),
          subtitle: Text(localTime(a['created_at']), style: secondary),
          onTap: () async {
            await mutate("/notifications/${a['id']}", {}, method: 'PATCH');
            if (!mounted) return;
            if (a['ticket_id'] != null) {
              await open(a['ticket_id']);
            } else {
              setState(() => tab = a['message'].startsWith('Notice') ? 0 : 3);
            }
          },
        ),
      ),
  ];
  @override
  Widget build(BuildContext context) {
    final count = alerts.where((a) => a['seen'] == 0).length;
    return working(
      operation,
      PopScope(
        canPop: tab != 4,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && tab == 4 && !busy) select(previousTab);
        },
        child: Scaffold(
          appBar: AppBar(
            leading: tab == 4
                ? BackButton(onPressed: () => select(previousTab))
                : Padding(padding: const EdgeInsets.all(10), child: mark(36)),
            title: Text(
              ['MyHanns', 'My reports', 'Report', 'Forum', 'Inbox'][tab],
            ),
            actions: [
              if (tab != 4)
                IconButton(
                  tooltip: 'Inbox',
                  icon: Badge.count(
                    count: count,
                    isLabelVisible: count > 0,
                    backgroundColor: danger,
                    child: const Icon(Icons.notifications_none),
                  ),
                  onPressed: () => select(4),
                ),
              profileMenu(),
            ],
          ),
          body: Arrival(
            key: ValueKey(tab),
            child: loading
                ? const BrandLoader('Loading your community…')
                : RefreshIndicator(
                    onRefresh: refresh,
                    child: ListView(
                      key: PageStorageKey(tab),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (error.isNotEmpty) problem(error, retry: refresh),
                        if (error.isEmpty || catalogue.isNotEmpty)
                          ...switch (tab) {
                            1 => reports(),
                            3 => forum(),
                            4 => inbox(),
                            _ => home(),
                          },
                      ],
                    ),
                  ),
          ),
          bottomNavigationBar: DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: line)),
            ),
            child: NavigationBar(
              selectedIndex: tab == 4 ? previousTab : tab,
              onDestinationSelected: (i) {
                if (i == 2) {
                  report();
                  return;
                }
                select(i);
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.receipt_long_outlined),
                  label: 'My reports',
                ),
                NavigationDestination(
                  icon: Icon(Icons.add_circle, size: 36, color: blue),
                  label: 'Report',
                ),
                NavigationDestination(
                  icon: Icon(Icons.forum_outlined),
                  label: 'Forum',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
