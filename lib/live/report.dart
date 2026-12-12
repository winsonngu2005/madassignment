part of 'resident.dart';

class Report extends StatefulWidget {
  final ResidentApi api;
  final Data catalogue;
  final int uid;
  const Report(this.api, this.catalogue, this.uid, {super.key});
  @override
  State<Report> createState() => _Report();
}

class _Report extends State<Report> {
  int step = 0;
  String get key => 'myhanns.draft.$origin.${widget.uid}';
  Data draft = {'priority': 'normal'};
  List<XFile> files = [];
  bool busy = true;
  String error = '';
  Future<void> writes = Future.value();
  String nonce = DateTime.now().microsecondsSinceEpoch.toString();
  List<Data> get categories =>
      (widget.catalogue['categories'] as List).cast<Data>();
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      final saved = await vault.read(key: key);
      if (saved != null) {
        final value = jsonDecode(saved);
        draft = value['data'];
        nonce = value['nonce'];
        for (final path in value['files']) {
          if (File(path).existsSync()) {
            files.add(XFile(path));
          } else {
            error = 'A photo expired. Attach it again.';
          }
        }
      }
    } catch (e) {
      error = 'Could not restore draft.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void update(Data values) {
    setState(() {
      draft.addAll(values);
      nonce = DateTime.now().microsecondsSinceEpoch.toString();
    });
    final saved = jsonEncode({
      'nonce': nonce,
      'data': draft,
      'files': files.map((f) => f.path).toList(),
    });
    writes = writes.then((_) => vault.write(key: key, value: saved)).catchError(
      (Object e) {
        if (mounted) setState(() => error = 'Unable to save draft.');
      },
    );
  }

  Future<void> attach(ImageSource source) async {
    try {
      final photo = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 84,
      );
      if (photo != null && mounted && files.length < 3) {
        files.add(photo);
        update({});
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = 'Allow photo access in Settings, then try again.',
        );
      }
    }
  }

  Future<void> next() async {
    if (busy) return;
    if (!categories.any((c) => c['id'] == draft['category_id'])) {
      setState(() => error = 'Select a category.');
      return;
    }
    if (step > 0 &&
        [
          'title',
          'zone',
          'location_desc',
        ].any((k) => (draft[k] ?? '').trim().isEmpty)) {
      setState(() => error = 'Enter a title, zone and location.');
      return;
    }
    if (step < 2) {
      setState(() {
        error = '';
        step++;
      });
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await writes;
      final result = await widget.api.call(
        '/tickets',
        data: {...draft}..removeWhere((k, v) => v == null),
        photos: files,
        nonce: nonce,
      );
      if (result['ticket']['ticket_no'] == null) {
        throw ApiFailure('Submission not confirmed. Retry.');
      }
      await vault.delete(key: key);
      if (mounted) {
        message(context, "Submitted ${result['ticket']['ticket_no']}");
        Navigator.pop(context, result['ticket']['id']);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Report an issue')),
    body: SafeArea(
      child: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          key: ValueKey(step),
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              'STEP ${step + 1} OF 3',
              style: const TextStyle(color: blue, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: busy ? null : (step + 1) / 3),
            if (step == 0) ...[
              heading('What needs attention?'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final c in categories)
                    ChoiceChip(
                      label: Text(c['name']),
                      selected: draft['category_id'] == c['id'],
                      onSelected: (_) => update({'category_id': c['id']}),
                    ),
                ],
              ),
              heading('Photos · ${files.length}/3'),
              if (files.length < 3)
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: () => attach(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Camera'),
                    ),
                    TextButton.icon(
                      onPressed: () => attach(ImageSource.gallery),
                      icon: const Icon(Icons.photo_outlined),
                      label: const Text('Gallery'),
                    ),
                  ],
                ),
            ],
            if (step == 1) ...[
              heading('Where is the issue?'),
              field(
                'Title',
                (v) => update({'title': v}),
                initial: draft['title'],
                limit: 140,
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final zone in widget.catalogue['zones'])
                    ChoiceChip(
                      label: Text('Zone $zone'),
                      selected: draft['zone'] == zone,
                      onSelected: (_) => update({'zone': zone}),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              field(
                'Location or landmark',
                (v) => update({'location_desc': v}),
                initial: draft['location_desc'],
                limit: 255,
              ),
              SwitchListTile(
                title: const Text('Add a map pin'),
                value: draft['lat'] != null,
                onChanged: (on) => update({
                  'lat': on ? 2.3414 : null,
                  'lng': on ? 111.8425 : null,
                }),
              ),
              if (draft['lat'] != null)
                ApproximateLocationMap(
                  latitude: draft['lat'],
                  longitude: draft['lng'],
                  isInteractive: true,
                  onLocationChanged: (a, b) => update({'lat': a, 'lng': b}),
                ),
              heading('Priority'),
              Wrap(
                spacing: 6,
                children: [
                  for (final p in ['low', 'normal', 'urgent'])
                    ChoiceChip(
                      label: Text(p),
                      selected: draft['priority'] == p,
                      onSelected: (_) => update({'priority': p}),
                    ),
                ],
              ),
              const Text('Use urgent for immediate safety or access concerns.'),
              const SizedBox(height: 12),
              field(
                'Description (optional)',
                (v) => update({'description': v}),
                initial: draft['description'],
                lines: 4,
                limit: 3000,
              ),
            ],
            if (step == 2) ...[
              heading('Review your report'),
              panel([
                Text(
                  categories.firstWhere(
                    (c) => c['id'] == draft['category_id'],
                  )['name'],
                ),
                heading(draft['title']),
                Text("Zone ${draft['zone']} · ${draft['location_desc']}"),
                Text("Priority · ${draft['priority']}"),
                if (draft['lat'] != null)
                  Text("Pin · ${draft['lat']}, ${draft['lng']}"),
                Text(draft['description'] ?? ''),
              ]),
            ],
            if (step != 1)
              for (final f in files)
                Column(
                  children: [
                    Image.file(File(f.path), height: 160),
                    if (step == 0)
                      TextButton(
                        onPressed: () {
                          files.remove(f);
                          update({});
                        },
                        child: const Text('Remove'),
                      ),
                  ],
                ),
            if (error.isNotEmpty)
              Text(error, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : next,
              child: Text(
                busy
                    ? 'Please wait…'
                    : step == 2
                    ? 'Submit report'
                    : 'Continue',
              ),
            ),
            if (step > 0)
              TextButton(
                onPressed: () => setState(() => step--),
                child: const Text('Back to edit'),
              ),
          ],
        ),
      ),
    ),
  );
}
