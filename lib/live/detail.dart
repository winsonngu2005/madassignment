part of 'resident.dart';

class Detail extends StatefulWidget {
  final ResidentApi api;
  final int id;
  const Detail(this.api, this.id, {super.key});
  @override
  State<Detail> createState() => _Detail();
}

class _Detail extends State<Detail> with LiveUpdates<Detail> {
  Data? bundle;
  String error = '', comment = '';
  int stars = 0;
  bool busy = false;
  String? operation;
  int generation = 0;

  @override
  ResidentApi get updatesApi => widget.api;
  @override
  bool get updatesPaused => busy;
  @override
  Future<void> reloadVisibleData() async {
    final current = generation;
    try {
      final next = await widget.api.call('/tickets/${widget.id}');
      if (!mounted ||
          generation != current ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      if (bundle == null ||
          bundle?['ticket']['version'] != next['ticket']['version'] ||
          error.isNotEmpty) {
        setState(() {
          bundle = next;
          error = '';
        });
      }
    } on ApiFailure catch (e) {
      if (e.status != 404) rethrow;
      if (mounted && generation == current) {
        setState(() {
          bundle = null;
          error = e.message;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load([String? action, Data? data]) async {
    if (busy) return;
    generation++;
    setState(() {
      busy = true;
      operation = switch (action) {
        'rate' => 'Sending rating…',
        'cancel' => 'Cancelling report…',
        'rework' => 'Requesting rework…',
        'confirm' => 'Confirming repair…',
        _ => null,
      };
      error = '';
    });
    try {
      final path = '/tickets/${widget.id}';
      final work = widget.api.call(
        action == null ? path : '$path/$action',
        data: action == null
            ? null
            : {'version': bundle!['ticket']['version'], ...?data},
      );
      bundle = action == null
          ? await work
          : await foreground<dynamic>(context, work);
      if (mounted && action != null) {
        message(context, switch (action) {
          'rate' => 'Thank you for your rating',
          'cancel' => 'Report cancelled',
          'rework' => 'Rework requested',
          _ => 'Repair confirmed',
        });
      }
    } catch (e) {
      error = e.toString();
      if (e is ApiFailure && [404, 409].contains(e.status)) bundle = null;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          operation = null;
        });
      }
    }
  }

  Future<void> reason(String action, String label) async {
    final value = await ask(context, label);
    if (value != null && mounted) await load(action, {'reason': value});
  }

  Widget evidence(List urls) => urls.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, url) in urls.indexed)
                Semantics(
                  button: true,
                  label: 'View photo ${i + 1}',
                  child: InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (c) => Dialog.fullscreen(
                        backgroundColor: navy,
                        child: SafeArea(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              InteractiveViewer(
                                maxScale: 5,
                                child: Center(child: photo(url, false)),
                              ),
                              Align(
                                alignment: Alignment.topRight,
                                child: CloseButton(
                                  color: Colors.white,
                                  onPressed: () => Navigator.pop(c),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: photo(url, true),
                    ),
                  ),
                ),
            ],
          ),
        );
  Widget photo(String url, bool thumbnail) => Image.network(
    '$origin$url',
    headers: widget.api.headers,
    width: thumbnail ? 90 : null,
    height: thumbnail ? 90 : null,
    fit: thumbnail ? BoxFit.cover : BoxFit.contain,
    loadingBuilder: (context, child, event) => event == null
        ? child
        : const SizedBox.square(
            dimension: 64,
            child: Center(child: Icon(Icons.image_outlined, color: muted)),
          ),
    errorBuilder: (_, _, _) => const SizedBox(
      width: 96,
      child: Text('Photo unavailable', style: TextStyle(color: danger)),
    ),
  );
  List<Widget> content(Data t) => [
    panel([
      Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(t['ticket_no'], style: secondary),
          statusTag(t),
        ],
      ),
      heading(t['title']),
      infoLine(
        Icons.category_outlined,
        "${t['category_name']} · ${capital(t['priority'])} priority",
      ),
      infoLine(
        Icons.place_outlined,
        "Zone ${t['zone']} · ${t['location_desc']}",
      ),
      if (active(t) && t['due_at'] != null)
        infoLine(Icons.schedule, "Due ${localTime(t['due_at'])}"),
      if ((t['description'] ?? '').isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(t['description']),
        ),
      if (t['acceptance_status'] == 'rework')
        infoLine(Icons.replay, "Rework requested · ${t['rework_reason']}"),
      if (t['lat'] != null)
        ApproximateLocationMap(
          latitude: (t['lat'] as num).toDouble(),
          longitude: (t['lng'] as num).toDouble(),
        ),
      if (t['photo_urls'].isNotEmpty) heading('Reported issue'),
      evidence(t['photo_urls']),
      if (['pending', 'accepted'].contains(t['status']))
        TextButton(
          style: TextButton.styleFrom(foregroundColor: danger),
          onPressed: busy
              ? null
              : () => reason('cancel', 'Reason for cancellation'),
          child: const Text('Cancel report'),
        ),
    ]),
    if (reviewing(t))
      panel([
        heading('Is the repair complete?'),
        Text("Automatic confirmation on ${localTime(t['acceptance_due_at'])}"),
        const SizedBox(height: 10),
        evidence(
          (bundle!['logs'] as List).lastWhere(
            (l) => l['to_status'] == 'completed' && l['photo_urls'].isNotEmpty,
            orElse: () => {'photo_urls': []},
          )['photo_urls'],
        ),
        FilledButton(
          onPressed: busy ? null : () => load('confirm'),
          child: const Text('Confirm repair'),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => reason('rework', 'What still needs fixing?'),
          child: const Text('Request rework'),
        ),
      ]),
    if (t['acceptance_status'] == 'accepted' && t['rating'] == null)
      panel([
        heading('Rate the repair'),
        Wrap(
          children: [
            for (int i = 1; i <= 5; i++)
              IconButton(
                tooltip: '$i stars',
                icon: Icon(
                  i <= stars ? Icons.star : Icons.star_border,
                  color: blue,
                ),
                onPressed: () => setState(() => stars = i),
              ),
          ],
        ),
        field(
          'Optional comment',
          (v) => comment = v,
          initial: comment,
          limit: 500,
        ),
        FilledButton(
          onPressed: busy || stars == 0
              ? null
              : () => load('rate', {'stars': stars, 'comment': comment}),
          child: const Text('Send rating'),
        ),
      ]),
    if (t['rating'] != null)
      panel([
        infoLine(Icons.star_rounded, "Your rating · ${t['rating']['stars']}/5"),
      ]),
    heading('Report history'),
    for (final event in (bundle!['logs'] as List).reversed)
      panel([
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            symbol(Icons.history),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event['note'],
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                  if (event['actor_name'] != null)
                    Text(event['actor_name'], style: secondary),
                  Text(localTime(event['created_at']), style: secondary),
                ],
              ),
            ),
          ],
        ),
        evidence(event['photo_urls']),
      ]),
  ];
  @override
  Widget build(BuildContext context) => working(
    operation,
    Scaffold(
      appBar: AppBar(title: const Text('Report details')),
      body: Arrival(
        child: busy && bundle == null
            ? const BrandLoader('Opening report…')
            : RefreshIndicator(
                onRefresh: () => load(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (error.isNotEmpty) problem(error, retry: () => load()),
                    if (bundle != null) ...content(bundle!['ticket']),
                  ],
                ),
              ),
      ),
    ),
  );
}
