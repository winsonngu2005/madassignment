part of 'resident.dart';

bool reviewing(Data t) => t['acceptance_status'] == 'awaiting_acceptance';
bool active(Data t) =>
    ['pending', 'accepted', 'in_progress'].contains(t['status']);
String status(Data t) => reviewing(t)
    ? 'Review repair'
    : t['status'].toString().replaceAll('_', ' ');

enum _AccountAction { edit, signOut }

const _forumTopics = ['General', 'Safety', 'Lost and found', 'Suggestion'];
const _forumTimeRanges = {
  'All time': 0,
  'Today': 1,
  'Last 7 days': 7,
  'Last 30 days': 30,
};
const _malaysiaOffset = Duration(hours: 8);
final _forumTimeZone = RegExp(r'(?:z|[+-]\d{2}:?\d{2})$', caseSensitive: false);

DateTime? _forumPostTime(Data post) {
  final timestamp = post['created_at'];
  if (timestamp is! String) return null;
  return DateTime.tryParse(
    _forumTimeZone.hasMatch(timestamp) ? timestamp : '${timestamp}Z',
  );
}

DateTime _forumCutoff(int days) {
  final today = DateTime.now().toUtc().add(_malaysiaOffset);
  return DateTime.utc(
    today.year,
    today.month,
    today.day - days + 1,
  ).subtract(_malaysiaOffset);
}

class Home extends StatefulWidget {
  final ResidentApi api;
  final Data user;
  final Future<void> Function() clear;
  final bool useDeviceServices;
  const Home(
    this.api,
    this.user,
    this.clear, {
    super.key,
    this.useDeviceServices = true,
  });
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

  bool busy = false;
  String search = '', filter = 'All';
  String forumQuery = '';
  String? forumTopic;
  String forumTime = _forumTimeRanges.keys.first;
  bool forumHot = false;
  int forumSearchKey = 0;
  final discussionTitle = TextEditingController();
  final discussionBody = TextEditingController();
  String discussionTopic = _forumTopics.first;
  String discussionError = '';
  bool choosingDiscussionTopic = false;
  bool postingDiscussion = false;
  late final offline = widget.useDeviceServices
      ? ResidentOfflineStore(user['id'])
      : null;
  late final dashboard = ResidentDashboard(api, offline);
  ResidentPush? push;
  StreamSubscription<ResidentDashboardState>? _inboxChanges;
  List<Data> get tickets => dashboard.state.tickets;
  List<Data> get news => dashboard.state.news;
  List<Data> get posts => dashboard.state.posts;
  List<Data> get alerts => dashboard.state.alerts;
  List<int> _inboxCursors = const [];
  List<Data> _olderInboxAlerts = const [];
  bool _olderInboxHasMore = false, _inboxPaging = false;
  Data get catalogue => dashboard.state.catalogue;
  List<Data> facilities = const [];
  double? hereLat, hereLng;
  bool facilitiesBusy = false;
  bool facilitiesFailed = false;
  bool facilitiesFromEstate = false;
  bool facilitiesExpanded = false;

  static const double estateLat = 2.28625;
  static const double estateLng = 111.84751;

  double estateDistanceKm(double lat, double lng) {
    const earth = 6371000.0;
    final dLat = (lat - estateLat) * math.pi / 180;
    final dLng = (lng - estateLng) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(estateLat * math.pi / 180) *
            math.cos(lat * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earth * math.asin(math.sqrt(a)) / 1000;
  }
  @override
  ResidentApi get updatesApi => api;
  @override
  bool get updatesPaused =>
      busy || dashboard.refreshing || dashboard.state.loading;
  @override
  Future<void> reloadVisibleData() async {
    await dashboard.refresh(background: true);
    unawaited(loadFacilities());
  }

  @override
  Future<bool> onServerReachable() {
    final service = push;
    if (service != null) unawaited(service.sync());
    return dashboard.sync();
  }

  @override
  void initState() {
    super.initState();
    final offlineStore = offline;
    if (offlineStore != null) {
      final service = ResidentPush(
        api,
        user['id'],
        (ticketId) {
          if (!mounted) return;
          if (ticketId == null) {
            select(4);
          } else {
            unawaited(open(ticketId));
          }
        },
        refreshInbox: () => unawaited(dashboard.refresh()),
        offline: offlineStore,
      );
      push = service;
      _inboxChanges = dashboard.stream.listen((state) {
        if (!state.loading && !state.offline && state.error.isEmpty) {
          service.updateInbox(state.alerts);
          service.updateTickets(state.tickets);
        }
      });
      unawaited(service.start(user['alerts'] == true));
    }
    unawaited(dashboard.start());
    unawaited(loadFacilities());
  }

  @override
  void dispose() {
    discussionTitle.dispose();
    discussionBody.dispose();
    unawaited(_inboxChanges?.cancel());
    push?.close();
    unawaited(dashboard.close());
    super.dispose();
  }

  Future<void> refresh() async {
    await dashboard.refresh();
    if (dashboard.state.offline) return;
    if (mounted && tab == 4 && _inboxCursors.isNotEmpty) {
      await _showInboxPage(_inboxCursors);
    }
    await sendQueued();
  }

  Future<void> sendQueued({String? retry}) async {
    try {
      if (await dashboard.sync(retry: retry)) await dashboard.refresh();
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> open(String id) async {
    final service = push;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Detail(
          api,
          id,
          syncNotifications: service == null
              ? null
              : () => unawaited(service.sync()),
        ),
      ),
    );
    if (mounted) await refresh();
  }

  Future<void> report() async {
    if (catalogue.isEmpty) {
      await refresh();
      if (!mounted || catalogue.isEmpty) return;
    }
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => Report(api, catalogue, user['id'], offline: offline),
      ),
    );
    if (!mounted || id == null) return;
    if (id.isNotEmpty && id != '0') {
      await open(id);
      return;
    }
    await dashboard.updateQueue();
    if (mounted) select(1);
  }

  Future<bool> mutate(String path, Data data, {String method = 'POST'}) async {
    if (busy) return false;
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
      if (!mounted) return false;
      if (operation != null) {
        message(context, switch (action) {
          'hide' => 'Message removed',
          _ => 'Sent to management',
        });
      }
      await refresh();
      return true;
    } catch (e) {
      if (mounted) message(context, e);
      return false;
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
      onTap: () => open(t['id'].toString()),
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

  void showReports(String nextFilter) {
    filter = nextFilter;
    search = '';
    select(1);
  }

  Widget reportHero() => Material(
    color: navy,
    borderRadius: BorderRadius.circular(24),
    clipBehavior: Clip.antiAlias,
    child: Ink(
      decoration: const BoxDecoration(
        image: DecorationImage(
          image: AssetImage(communityCourtyard),
          fit: BoxFit.cover,
          alignment: Alignment(0, -.25),
          colorFilter: ColorFilter.mode(Color(0x220a1930), BlendMode.srcOver),
        ),
      ),
      child: _SpringPress(
        child: InkWell(
          onTap: report,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 18, 24),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.add_a_photo_outlined,
                        color: Color(0xffc8e1ff),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Report an issue',
                        style: titleStyle.copyWith(
                          fontSize: 25,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Send a photo and location to management.',
                        style: TextStyle(color: Color(0xffe1ebf4), height: 1.4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                const CircleAvatar(
                  radius: 21,
                  backgroundColor: Colors.white,
                  foregroundColor: navy,
                  child: Icon(Icons.arrow_forward_rounded, size: 21),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget overview() {
    final counts = [
      ('Active', tickets.where(active).length, Icons.build_outlined),
      ('Review', tickets.where(reviewing).length, Icons.fact_check_outlined),
      (
        'Completed',
        tickets.where((t) => t['status'] == 'completed').length,
        Icons.task_alt,
      ),
    ];
    return Material(
      color: tint,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (final (label, count, icon) in counts)
            Expanded(
              child: InkWell(
                onTap: () => showReports(label),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      Icon(icon, color: blue, size: 20),
                      const SizedBox(height: 4),
                      _RollingCount(count),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: secondary.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> loadFacilities({bool reposition = false}) async {
    if (!mounted || facilitiesBusy) return;
    setState(() {
      facilitiesBusy = true;
      facilitiesFailed = false;
    });
    if (reposition) {
      hereLat = null;
      hereLng = null;
    }
    try {
      if (hereLat == null) {
        final fix = await facilityPosition(askPermission: reposition);
        if (!mounted) return;
        hereLat = fix?.latitude;
        hereLng = fix?.longitude;
      }
      final lat = hereLat;
      final lng = hereLng;
      final fromEstate =
          lat == null || lng == null || estateDistanceKm(lat, lng) > 25;
      final rows = await api.call(
        '/facilities/nearby',
        data: {
          'lat': fromEstate ? null : lat,
          'lng': fromEstate ? null : lng,
          'limit': 20,
        },
      ) as List;
      if (!mounted) return;
      facilities = rows.cast<Data>();
      facilitiesFromEstate = fromEstate;
    } on ApiFailure {
      facilitiesFailed = true;
    } finally {
      if (mounted) setState(() => facilitiesBusy = false);
    }
  }

  Future<Position?> facilityPosition({required bool askPermission}) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && askPermission && mounted) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      try {
        return await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 8),
          ),
        );
      } catch (_) {
        return await Geolocator.getLastKnownPosition();
      }
    } catch (_) {
      // Location is optional; the server can use the community centre.
      return null;
    }
  }

  String? facilityDistance(Data f) {
    final metres = (f['distance_m'] as num?)?.toDouble();
    if (facilitiesFromEstate || metres == null) return null;
    if (metres < 1000) return '${metres.round()} m away';
    return '${(metres / 1000).toStringAsFixed(1)} km away';
  }

  String facilityKind(String? kind) => switch (kind) {
    'office' => 'Management office',
    'pool' => 'Swimming',
    'gym' => 'Fitness',
    'garden' => 'Outdoor space',
    'recreation' => 'Playground',
    'hall' => 'Event space',
    'sauna' => 'Wellness',
    'lounge' => 'Residents’ lounge',
    'sports' => 'Sports',
    'games' => 'Indoor recreation',
    _ => 'Facility',
  };

  IconData facilityIcon(String? kind) => switch (kind) {
    'office' => Icons.support_agent_outlined,
    'pool' => Icons.pool,
    'gym' => Icons.fitness_center,
    'garden' => Icons.park_outlined,
    'recreation' => Icons.child_care_outlined,
    'hall' => Icons.meeting_room_outlined,
    'sauna' => Icons.spa_outlined,
    'lounge' => Icons.weekend_outlined,
    'sports' => Icons.sports_tennis,
    'games' => Icons.sports_esports_outlined,
    _ => Icons.place_outlined,
  };

  Widget facilityRow(Data f) => Card(
    child: ListTile(
      leading: symbol(facilityIcon(f['kind']?.toString())),
      title: Text(f['name'].toString()),
      subtitle: Text(facilityKind(f['kind']?.toString())),
      trailing: const Icon(Icons.map_outlined),
      onTap: () => facilityMap(f),
    ),
  );

  Future<void> facilityMap(Data f) async {
    final lat = (f['lat'] as num?)?.toDouble();
    final lng = (f['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;
    final distance = facilityDistance(f);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: canvas,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                f['name'].toString(),
                style: titleStyle.copyWith(fontSize: 20),
              ),
              const SizedBox(height: 4),
              Text(
                '${facilityKind(f['kind']?.toString())} · ${f['address']}',
                style: secondary,
              ),
              const SizedBox(height: 14),
              ApproximateLocationMap(latitude: lat, longitude: lng),
              const SizedBox(height: 12),
              Text(
                distance == null
                    ? 'Approximate building location at Hanns Residence.'
                    : 'Approximate building location · $distance from your device.',
                style: secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> home() => [
    reportHero(),
    heading('Report overview'),
    overview(),
    const SizedBox(height: 10),
    if (tickets.any(reviewing)) heading('Ready for your review'),
    ...tickets.where(reviewing).map(row),
    Row(
      children: [
        Expanded(child: heading('Active reports')),
        TextButton(
          onPressed: () => showReports('Active'),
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
    Row(
      children: [
        Expanded(child: heading('Nearby facilities')),
        TextButton(
          onPressed: facilitiesBusy
              ? null
              : () => loadFacilities(reposition: true),
          child: const Text('Refresh'),
        ),
      ],
    ),
    if (facilities.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          "Hanns Residence, Jalan Wong King Huo, Sibu",
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    if (facilitiesFailed)
      emptyView(
        Icons.place_outlined,
        'Could not load nearby facilities. Tap Refresh to try again.',
      )
    else if (facilities.isEmpty)
      emptyView(
        Icons.place_outlined,
        facilitiesBusy
            ? 'Loading Hanns Residence facilities…'
            : 'No facilities listed yet.',
      ),
    ...(facilitiesExpanded ? facilities : facilities.take(3)).map(facilityRow),
    if (facilities.length > 3)
      TextButton(
        onPressed: () => setState(() => facilitiesExpanded = !facilitiesExpanded),
        child: Text(
          facilitiesExpanded ? 'Show fewer facilities' : 'View all facilities',
        ),
      ),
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

  Widget feedSearch({
    required String label,
    required Key key,
    required String value,
    required ValueChanged<String> onChanged,
    required VoidCallback onClear,
  }) => KeyedSubtree(
    key: key,
    child: field(
      label,
      onChanged,
      initial: value,
      icon: Icons.search,
      suffix: value.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close),
              onPressed: onClear,
            ),
    ),
  );

  Widget feedFilters({
    required List<String> options,
    required String selected,
    required ValueChanged<String> onSelected,
  }) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final label in options)
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: ChoiceChip(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              showCheckmark: false,
              label: Text(label),
              selected: selected == label,
              onSelected: (_) => onSelected(label),
            ),
          ),
      ],
    ),
  );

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
      for (final report in dashboard.state.queued)
        Card(
          child: ListTile(
            leading: const Icon(Icons.cloud_upload_outlined),
            title: Text(report.data['title']),
            subtitle: Text(
              report.error ?? 'Saved on this phone. Waiting to sync.',
            ),
            trailing: TextButton(
              onPressed: () => sendQueued(retry: report.nonce),
              child: const Text('Retry'),
            ),
          ),
        ),
      feedSearch(
        label: 'Search title or number',
        key: ValueKey(searchKey),
        value: search,
        onChanged: (value) => setState(() => search = value),
        onClear: () {
          FocusScope.of(context).unfocus();
          setState(() {
            search = '';
            searchKey++;
          });
        },
      ),
      feedFilters(
        options: const ['All', 'Active', 'Review', 'Completed', 'Closed'],
        selected: filter,
        onSelected: (value) => setState(() => filter = value),
      ),
      const SizedBox(height: 14),
      if (filtered.isEmpty && dashboard.state.queued.isEmpty)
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

  Future<void> postDiscussion() async {
    final title = discussionTitle.text.trim();
    final body = discussionBody.text.trim();
    if (postingDiscussion || title.isEmpty || body.isEmpty) return;

    FocusScope.of(context).unfocus();
    setState(() {
      postingDiscussion = true;
      discussionError = '';
    });
    try {
      await foreground(
        context,
        api.call(
          '/forum',
          data: {'title': title, 'body': body, 'topic': discussionTopic},
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          postingDiscussion = false;
          discussionError = error.toString();
        });
      }
      return;
    }
    if (!mounted) return;

    discussionTitle.clear();
    discussionBody.clear();
    setState(() {
      postingDiscussion = false;
      discussionTopic = _forumTopics.first;
      choosingDiscussionTopic = false;
    });
    message(context, 'Discussion posted');
    await refresh();
  }

  Widget discussionComposer() {
    final hasTitle = discussionTitle.text.trim().isNotEmpty;
    final showMessage = hasTitle || discussionBody.text.isNotEmpty;
    final canPost =
        !postingDiscussion && hasTitle && discussionBody.text.trim().isNotEmpty;
    final duration = reduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: _avatar(user['name']),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Material(
                    color: canvas,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(20),
                    child: Semantics(
                      label: 'Discussion title',
                      child: _discussionField(
                        discussionTitle,
                        'Share something…',
                        limit: 140,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _SpringPress(
                  enabled: canPost,
                  child: IconButton.filled(
                    tooltip: 'Post discussion',
                    onPressed: canPost ? postDiscussion : null,
                    icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                  ),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: postingDiscussion
                    ? null
                    : () {
                        FocusScope.of(context).unfocus();
                        setState(
                          () => choosingDiscussionTopic =
                              !choosingDiscussionTopic,
                        );
                      },
                icon: Icon(
                  choosingDiscussionTopic
                      ? Icons.expand_less
                      : Icons.expand_more,
                  size: 18,
                ),
                iconAlignment: IconAlignment.end,
                label: Text(discussionTopic),
              ),
            ),
            if (choosingDiscussionTopic)
              Wrap(
                spacing: 6,
                children: [
                  for (final topic in _forumTopics)
                    ChoiceChip(
                      label: Text(topic),
                      selected: topic == discussionTopic,
                      onSelected: postingDiscussion
                          ? null
                          : (_) => setState(() {
                              discussionTopic = topic;
                              choosingDiscussionTopic = false;
                            }),
                    ),
                ],
              ),
            AnimatedSize(
              key: const ValueKey('discussion-message-reveal'),
              alignment: Alignment.topCenter,
              duration: duration,
              curve: Curves.easeOutCubic,
              child: showMessage
                  ? Column(
                      children: [
                        const Divider(height: 1, color: line),
                        _discussionField(
                          discussionBody,
                          'Message',
                          limit: 3000,
                          lines: 4,
                          focusedBorder: const UnderlineInputBorder(
                            borderSide: BorderSide(color: blue),
                          ),
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            if (postingDiscussion)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(
                  value: reduced(context) ? 0 : null,
                  semanticsLabel: 'Posting discussion',
                ),
              ),
            if (discussionError.isNotEmpty) problem(discussionError),
          ],
        ),
      ),
    );
  }

  Widget _forumPicker(
    BuildContext context, {
    required String selected,
    required Iterable<String> options,
    required String tooltip,
    required IconData icon,
    required ValueChanged<String> onSelected,
  }) => PopupMenuButton<String>(
    tooltip: tooltip,
    position: PopupMenuPosition.under,
    offset: const Offset(0, 5),
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    shape: cardShape.copyWith(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
    ),
    popUpAnimationStyle: reduced(context) ? AnimationStyle.noAnimation : null,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final option in options)
        PopupMenuItem(
          value: option,
          child: Row(
            children: [
              Expanded(child: Text(option)),
              if (selected == option)
                const Icon(Icons.check, size: 18, color: blue),
            ],
          ),
        ),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: blue, size: 17),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              selected,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: secondary.copyWith(
                color: blue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Icon(Icons.expand_more, color: blue, size: 17),
        ],
      ),
    ),
  );

  Widget _discussionField(
    TextEditingController controller,
    String label, {
    required int limit,
    int lines = 1,
    InputBorder focusedBorder = InputBorder.none,
  }) => TextFormField(
    controller: controller,
    onChanged: (_) => setState(() {}),
    readOnly: postingDiscussion,
    minLines: lines,
    maxLines: lines,
    maxLength: limit,
    style: secondary.copyWith(color: ink, fontSize: 16),
    buildCounter:
        (context, {required currentLength, required isFocused, maxLength}) =>
            isFocused || currentLength > 0
            ? Text(
                '$currentLength/$maxLength',
                style: secondary.copyWith(fontSize: 11),
              )
            : null,
    decoration: InputDecoration(
      hintText: label,
      alignLabelWithHint: true,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: focusedBorder,
      contentPadding: const EdgeInsets.fromLTRB(14, 15, 14, 12),
    ),
  );

  List<Data> repliesFor(Data post) => posts
      .where((item) => item['parent'] == post['id'])
      .toList()
      .reversed
      .toList();

  Future<void> reply(Data post) async {
    if (busy) return;
    final motion = !reduced(context);
    final sent = await showGeneralDialog<bool>(
      context: context,
      barrierColor: Colors.black54,
      useRootNavigator: false,
      transitionDuration: motion
          ? const Duration(milliseconds: 370)
          : Duration.zero,
      transitionBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
          animation.drive(
            CurveTween(
              curve: animation.status == AnimationStatus.reverse
                  ? Curves.easeOutCubic
                  : _settle,
            ),
          ),
        ),
        child: child,
      ),
      pageBuilder: (_, _, _) => SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Material(
              color: Colors.white,
              clipBehavior: Clip.antiAlias,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              child: _ReplySheet(
                post,
                user,
                repliesFor(post),
                api,
                (reply, onRemoved) => moderation(reply, onRemoved: onRemoved),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && sent == true) {
      message(context, 'Reply sent');
      await refresh();
    }
  }

  List<Widget> forum() {
    final term = forumQuery.trim().toLowerCase();
    final days = _forumTimeRanges[forumTime]!;
    final cutoff = days == 0 ? null : _forumCutoff(days);
    final replyCounts = <int, int>{};
    for (final post in posts) {
      final parent = post['parent'];
      if (parent is int)
        replyCounts.update(parent, (count) => count + 1, ifAbsent: () => 1);
    }
    int score(Data post) =>
        (int.tryParse('${post['likes']}') ?? 0) +
        (replyCounts[post['id']] ?? 0);
    int postedAt(Data post) =>
        _forumPostTime(post)?.millisecondsSinceEpoch ?? 0;
    final filtered = posts
        .where(
          (post) =>
              post['parent'] == null &&
              (forumTopic == null || post['topic'] == forumTopic) &&
              (cutoff == null ||
                  (_forumPostTime(post)?.compareTo(cutoff) ?? -1) >= 0) &&
              [post['title'], post['body'], post['name']]
                  .whereType<String>()
                  .any((value) => value.toLowerCase().contains(term)),
        )
        .toList();
    if (forumHot) {
      filtered.sort((a, b) {
        final engagement = score(b).compareTo(score(a));
        if (engagement != 0) return engagement;
        final recency = postedAt(b).compareTo(postedAt(a));
        return recency != 0
            ? recency
            : b['id'].toString().compareTo(a['id'].toString());
      });
    }
    final filtersActive =
        term.isNotEmpty || forumTopic != null || cutoff != null;
    return [
      discussionComposer(),
      feedSearch(
        key: ValueKey(('forum-search', forumSearchKey)),
        label: 'Search discussions',
        value: forumQuery,
        onChanged: (value) => setState(() => forumQuery = value),
        onClear: () {
          FocusScope.of(context).unfocus();
          setState(() {
            forumQuery = '';
            forumSearchKey++;
          });
        },
      ),
      feedFilters(
        options: const ['All', ..._forumTopics],
        selected: forumTopic ?? 'All',
        onSelected: (value) =>
            setState(() => forumTopic = value == 'All' ? null : value),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _forumPicker(
            context,
            selected: forumTime,
            options: _forumTimeRanges.keys,
            tooltip: 'Filter discussions by time',
            icon: Icons.calendar_today_outlined,
            onSelected: (value) => setState(() => forumTime = value),
          ),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Latest')),
              ButtonSegment(value: true, label: Text('Hot')),
            ],
            selected: {forumHot},
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              foregroundColor: muted,
              selectedForegroundColor: Colors.white,
              selectedBackgroundColor: blue,
              side: const BorderSide(color: line),
            ),
            onSelectionChanged: (value) =>
                setState(() => forumHot = value.single),
          ),
        ],
      ),
      const SizedBox(height: 14),
      if (filtered.isEmpty)
        emptyView(
          filtersActive ? Icons.search_off : Icons.forum_outlined,
          filtersActive
              ? 'No discussions match your search or filters.'
              : 'Start the first discussion.',
          action: filtersActive
              ? TextButton(
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    setState(() {
                      forumTopic = null;
                      forumQuery = '';
                      forumTime = _forumTimeRanges.keys.first;
                      forumSearchKey++;
                    });
                  },
                  child: const Text('Reset filters'),
                )
              : null,
        ),
      for (final post in filtered)
        forumPost(post, replyCounts[post['id']] ?? 0),
    ];
  }

  Widget forumPost(Data post, int replyCount) {
    final liked = post['liked'] == 1;
    final open = busy ? null : () => reply(post);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 2),
            child: Row(
              children: [
                _avatar(post['name']),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post['name'],
                        style: titleStyle.copyWith(fontSize: 16),
                      ),
                      Text(
                        localTime(post['created_at']),
                        style: secondary.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                moderation(post),
              ],
            ),
          ),
          InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Text(
                        post['topic'],
                        style: const TextStyle(
                          color: blue,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(post['title'], style: titleStyle.copyWith(fontSize: 18)),
                  const SizedBox(height: 4),
                  Text(
                    post['body'],
                    style: const TextStyle(fontSize: 16, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Wrap(
              spacing: 4,
              children: [
                Tooltip(
                  message: liked ? 'Unlike post' : 'Like post',
                  child: TextButton.icon(
                    style: forumAction,
                    onPressed: busy
                        ? null
                        : () => mutate("/forum/${post['id']}/like", {}),
                    icon: Icon(
                      liked ? Icons.favorite : Icons.favorite_border,
                      color: liked ? danger : null,
                    ),
                    label: Text("${post['likes']}"),
                  ),
                ),
                Tooltip(
                  message: 'View replies',
                  child: TextButton.icon(
                    style: forumAction,
                    onPressed: open,
                    icon: const Icon(Icons.chat_bubble_outline, size: 22),
                    label: Text('$replyCount'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget moderation(Data p, {VoidCallback? onRemoved}) {
    final own = p['author'] == user['id'];
    if (!own) {
      return IconButton(
        tooltip: 'Report message',
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          foregroundColor: muted,
          backgroundColor: canvas,
        ),
        onPressed: busy
            ? null
            : () async {
                final reported = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) =>
                      _ForumReportDialog(api: api, postId: p['id'].toString()),
                );
                if (mounted && reported == true)
                  message(context, 'Sent to management');
              },
        icon: const Icon(Icons.flag_outlined),
      );
    }
    final onPressed = busy
        ? null
        : () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                scrollable: true,
                title: _dismissibleTitle(c, 'Remove this message?'),
                titlePadding: _dismissibleTitlePadding,
                actions: [
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: danger),
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Remove'),
                  ),
                ],
              ),
            );
            if (ok == true && mounted) {
              final changed = await mutate("/forum/${p['id']}/hide", {
                'reason': 'Author removed',
              });
              if (changed) onRemoved?.call();
            }
          };
    return IconButton(
      tooltip: 'Remove message',
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        foregroundColor: danger,
        backgroundColor: canvas,
      ),
      onPressed: onPressed,
      icon: const Icon(Icons.delete_outline),
    );
  }

  Future<void> editProfile() async {
    final updated = await Navigator.push<Data>(
      context,
      MaterialPageRoute(builder: (_) => _EditProfile(api, user)),
    );
    if (!mounted || updated == null) return;
    setState(() => user = updated);
    unawaited(push?.configure(user['alerts'] == true));
    message(context, 'Profile updated');
    await refresh();
  }

  Future<void> signOut() async {
    setState(() {
      busy = true;
      operation = 'Signing out…';
    });
    try {
      await push?.unregister();
      final logout = api.call('/auth/logout', data: {});
      if (mounted) {
        await foreground(context, logout);
      } else {
        await logout;
      }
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

  Future<void> _showInboxPage(List<int> cursors) async {
    if (_inboxPaging) return;
    if (cursors.isEmpty) {
      setState(() {
        _inboxCursors = const [];
        _olderInboxAlerts = const [];
        _olderInboxHasMore = false;
      });
      return;
    }

    setState(() => _inboxPaging = true);
    try {
      final page = await api.call(
        '/notifications/older',
        method: 'GET',
        data: {'before_id': cursors.last},
      ) as Data;
      if (!mounted) return;
      setState(() {
        _inboxCursors = cursors;
        _olderInboxAlerts = (page['alerts'] as List).cast<Data>();
        _olderInboxHasMore = page['has_more'] == true;
      });
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => _inboxPaging = false);
    }
  }

  List<Widget> inbox() {
    final viewingHistory = _inboxCursors.isNotEmpty;
    final page = viewingHistory ? _olderInboxAlerts : alerts;
    final hasOlder = viewingHistory
        ? _olderInboxHasMore
        : dashboard.state.hasOlderAlerts;
    return [
      if (viewingHistory || hasOlder)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: !viewingHistory || _inboxPaging || busy
                  ? null
                  : () => _showInboxPage(
                      _inboxCursors.sublist(0, _inboxCursors.length - 1),
                    ),
              child: const Text('Newer'),
            ),
            TextButton(
              onPressed: !hasOlder || page.isEmpty || _inboxPaging || busy
                  ? null
                  : () => _showInboxPage([
                      ..._inboxCursors,
                      page.last['id'] as int,
                    ]),
              child: const Text('Older'),
            ),
          ],
        ),
      if (_inboxPaging) const LinearProgressIndicator(),
      if (page.isEmpty) emptyView(Icons.inbox_outlined, 'Your inbox is empty.'),
      for (final a in page)
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 6,
            ),
            leading: symbol(
              a['seen'] == true ? Icons.drafts_outlined : Icons.markunread,
              color: a['seen'] == true ? muted : blue,
            ),
            title: Text(
              a['message']?.toString() ?? '',
              style: TextStyle(
                fontWeight: a['seen'] == true
                    ? FontWeight.normal
                    : FontWeight.bold,
              ),
            ),
            subtitle: Text(localTime(a['created_at']), style: secondary),
            onTap: () async {
              if (busy || _inboxPaging) return;
              if (a['seen'] != true) {
                await mutate("/notifications/${a['id']}", {}, method: 'PATCH');
              }
              if (!mounted) return;
              final ticketId = a['ticket_id']?.toString();
              if (ticketId != null && ticketId.isNotEmpty) {
                await open(ticketId);
              } else {
                final notice = a['message']?.toString().startsWith('Notice') ??
                    false;
                select(notice ? 0 : 3);
              }
            },
          ),
        ),
    ];
  }
  @override
  Widget build(BuildContext context) =>
      BlocBuilder<ResidentDashboard, ResidentDashboardState>(
        bloc: dashboard,
        builder: buildDashboard,
      );

  Widget buildDashboard(BuildContext context, ResidentDashboardState state) {
    final count = state.unreadAlerts;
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
            child: state.loading
                ? const BrandLoader('Loading your community…')
                : RefreshIndicator(
                    onRefresh: refresh,
                    child: ListView(
                      key: PageStorageKey(
                        tab == 4 ? (tab, _inboxCursors.length) : tab,
                      ),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        math.max(
                          16,
                          (MediaQuery.sizeOf(context).width - 640) / 2,
                        ),
                        12,
                        math.max(
                          16,
                          (MediaQuery.sizeOf(context).width - 640) / 2,
                        ),
                        16,
                      ),
                      children: [
                        if (state.error.isNotEmpty)
                          problem(state.error, retry: refresh),
                        if (state.error.isEmpty ||
                            catalogue.isNotEmpty ||
                            state.queued.isNotEmpty)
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
          bottomNavigationBar: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(14, 5, 14, 8),
            child: Align(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: _ResidentNav(
                  selected: tab == 4 ? previousTab : tab,
                  onSelect: select,
                  onReport: report,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
