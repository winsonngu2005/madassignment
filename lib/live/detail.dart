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
      error = '';
    });
    try {
      final path = '/tickets/${widget.id}';
      bundle = await widget.api.call(
        action == null ? path : '$path/$action',
        data: action == null
            ? null
            : {'version': bundle!['ticket']['version'], ...?data},
      );
    } catch (e) {
      error = e.toString();
      if (e is ApiFailure && [404, 409].contains(e.status)) bundle = null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reason(String action, String label) async {
    final value = await ask(context, label);
    if (value != null && mounted) await load(action, {'reason': value});
  }

  Widget evidence(List urls) => Wrap(
    spacing: 6,
    children: [
      for (final url in urls)
        InkWell(
          onTap: () => showDialog(
            context: context,
            builder: (c) => Dialog(
              child: InteractiveViewer(
                child: Image.network(
                  '$origin$url',
                  headers: widget.api.headers,
                ),
              ),
            ),
          ),
          child: Image.network(
            '$origin$url',
            headers: widget.api.headers,
            width: 105,
            height: 100,
            fit: BoxFit.cover,
            errorBuilder: (_, e, s) => const Text('Photo unavailable'),
          ),
        ),
    ],
  );
  List<Widget> content(Data t) => [
    panel([
      Text(
        "${t['ticket_no']} · ${status(t)}",
        style: const TextStyle(color: blue, fontWeight: FontWeight.bold),
      ),
      heading(t['title']),
      Text("${t['category_name']} · ${t['priority']}"),
      Text("Zone ${t['zone']} · ${t['location_desc']}"),
      Text(t['description'] ?? ''),
      if (t['lat'] != null)
        ApproximateLocationMap(
          latitude: (t['lat'] as num).toDouble(),
          longitude: (t['lng'] as num).toDouble(),
        ),
      evidence(t['photo_urls']),
      if (active(t) && t['due_at'] != null)
        Text("Due ${localTime(t['due_at'])}"),
      if (['pending', 'accepted'].contains(t['status']))
        TextButton(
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
        field('Optional comment', (v) => comment = v, limit: 500),
        FilledButton(
          onPressed: busy || stars == 0
              ? null
              : () => load('rate', {'stars': stars, 'comment': comment}),
          child: const Text('Send rating'),
        ),
      ]),
    if (t['rating'] != null) Text("Your rating · ${t['rating']['stars']}/5"),
    heading('Report history'),
    for (final event in (bundle!['logs'] as List).reversed)
      panel([
        Text(localTime(event['created_at'])),
        Text(event['note']),
        evidence(event['photo_urls']),
      ]),
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Report details')),
    body: RefreshIndicator(
      onRefresh: () => load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error.isNotEmpty)
            panel([
              Text(error),
              TextButton(
                onPressed: () => load(),
                child: const Text('Refresh report'),
              ),
            ]),
          if (bundle != null) ...content(bundle!['ticket']),
        ],
      ),
    ),
  );
}
