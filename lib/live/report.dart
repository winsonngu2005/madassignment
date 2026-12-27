part of 'resident.dart';

class Report extends StatefulWidget {
  final ResidentApi api;
  final Data catalogue;
  final String uid;
  final ResidentOfflineStore? offline;
  const Report(this.api, this.catalogue, this.uid, {super.key, this.offline});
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
  bool locating = false;
  bool requestedInitialLocation = false;
  String? locationHint;
  int addressField = 0, mapPosition = 0;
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

  Future<void> locate({bool ask = true}) async {
    if (locating) return;
    final previousPin = (draft['lat'], draft['lng']);
    final previousAddress = draft['location_desc'];
    setState(() {
      locating = true;
      locationHint = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted)
          locationHint = 'Turn on location or place the pin manually.';
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && ask) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        if (mounted)
          locationHint = 'You can enter a landmark or place the pin manually.';
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!mounted || step != 1 || previousPin != (draft['lat'], draft['lng']))
        return;
      mapPosition++;
      update({'lat': position.latitude, 'lng': position.longitude});
      if ((previousAddress ?? '').toString().trim().isNotEmpty) return;
      final places = await Geocoding()
          .placemarkFromCoordinates(position.latitude, position.longitude)
          .timeout(const Duration(seconds: 5));
      if (!mounted ||
          step != 1 ||
          draft['location_desc'] != previousAddress ||
          (draft['lat'], draft['lng']) !=
              (position.latitude, position.longitude))
        return;
      final place = places.firstOrNull;
      final address = [place?.street, place?.locality, place?.postalCode]
          .whereType<String>()
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toSet()
          .join(', ');
      if (address.isEmpty) return;
      addressField++;
      update({'location_desc': address.characters.take(255).toString()});
    } catch (_) {
      if (mounted)
        locationHint = draft['lat'] == null
            ? 'Could not get your location. You can place the pin manually.'
            : 'You can type a landmark if the address is unavailable.';
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  void back() {
    if (busy) return;
    if (step == 0) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      step--;
      error = '';
    });
  }

  Future<void> next() async {
    FocusScope.of(context).unfocus();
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
      if (step == 1 && draft['lat'] == null && !requestedInitialLocation) {
        requestedInitialLocation = true;
        unawaited(locate());
      }
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final id = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SubmissionDialog((progress) async {
          await writes;
          if (!mounted) throw ApiFailure('Report closed.');
          final data = {...draft}..removeWhere((k, v) => v == null);
          final session = widget.api.token;
          Data ticket;
          try {
            final result = await widget.api.call(
              '/tickets',
              data: data,
              photos: files,
              nonce: nonce,
              onUpload: progress,
            );
            final confirmed = result['ticket'] as Data?;
            if (confirmed == null ||
                confirmed['ticket_no'] == null ||
                confirmed['id'] == null) {
              throw ApiFailure('Missing report number. Retry.');
            }
            ticket = confirmed;
          } on ApiFailure catch (error) {
            final offline = widget.offline;
            if (offline == null ||
                !error.canRetry ||
                session == null ||
                session != widget.api.token)
              rethrow;
            await offline.enqueue(nonce, data, files);
            ticket = {'id': '0'};
          }
          try {
            await vault.delete(key: key);
          } catch (_) {
            // A confirmed report must never be shown as a failed upload.
            if (mounted) {
              setState(() => error = 'Could not clear the saved draft.');
            }
          }
          return ticket;
        }),
      );
      if (mounted && id != null) {
        if (error.isNotEmpty) message(context, error, warning: true);
        Navigator.pop(context, id);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => working(
    busy && step == 0 ? 'Opening draft…' : null,
    PopScope(
      canPop: step == 0 && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: back),
          title: const Text('Report an issue'),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxHeight < 300;
              final header = Container(
                decoration: const BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.all(Radius.circular(18)),
                ),
                margin: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          'Step ${step + 1} of 3',
                          style: const TextStyle(
                            color: blue,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          ['Category', 'Details', 'Review'][step],
                          style: secondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (int i = 0; i < 3; i++)
                          Expanded(
                            child: AnimatedContainer(
                              duration: Duration(
                                milliseconds: reduced(context) ? 0 : 280,
                              ),
                              height: 5,
                              margin: EdgeInsets.only(right: i == 2 ? 0 : 6),
                              decoration: BoxDecoration(
                                color: i <= step ? blue : line,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
              final footer = Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: line)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error.isNotEmpty) problem(error),
                    _SpringPress(
                      enabled: !busy,
                      child: FilledButton(
                        onPressed: busy ? null : next,
                        child: Text(step == 2 ? 'Submit report' : 'Continue'),
                      ),
                    ),
                  ],
                ),
              );
              return Column(
                children: [
                  compact ? const SizedBox.shrink() : header,
                  Expanded(
                    key: const ValueKey('wizard-content'),
                    child: Arrival(
                      key: ValueKey(step),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (step == 0) ...[
                              heading('What needs attention?'),
                              LayoutBuilder(
                                builder: (context, box) {
                                  final wide =
                                      box.maxWidth >= 340 &&
                                      MediaQuery.textScalerOf(context)
                                              .scale(14) <=
                                          17;
                                  return Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: [
                                      for (final c in categories)
                                        SizedBox(
                                          width: wide
                                              ? (box.maxWidth - 10) / 2
                                              : box.maxWidth,
                                          child: category(c, wide),
                                        ),
                                    ],
                                  );
                                },
                              ),
                              heading('Photos · ${files.length}/3'),
                              const Text(
                                'Optional · Up to 5 MB per photo',
                                style: secondary,
                              ),
                              const SizedBox(height: 10),
                              if (files.length < 3)
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          attach(ImageSource.camera),
                                      icon: const Icon(
                                        Icons.camera_alt_outlined,
                                      ),
                                      label: const Text('Camera'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          attach(ImageSource.gallery),
                                      icon: const Icon(Icons.photo_outlined),
                                      label: const Text('Gallery'),
                                    ),
                                  ],
                                ),
                            ],
                            if (step == 1)
                              panel([
                                const Text('Issue details', style: titleStyle),
                                const SizedBox(height: 20),
                                field(
                                  'Title',
                                  (v) => update({'title': v}),
                                  initial: draft['title'],
                                  limit: 140,
                                ),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    for (final zone
                                        in widget.catalogue['zones'])
                                      ChoiceChip(
                                        label: Text('Zone $zone'),
                                        selected: draft['zone'] == zone,
                                        onSelected: (_) =>
                                            update({'zone': zone}),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                KeyedSubtree(
                                  key: ValueKey(('address', addressField)),
                                  child: field(
                                    'Location or landmark',
                                    (v) => update({'location_desc': v}),
                                    initial: draft['location_desc'],
                                    limit: 255,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: locating ? null : () => locate(),
                                  icon: const Icon(Icons.my_location),
                                  label: Text(
                                    locating
                                        ? 'Finding location…'
                                        : 'Use my location',
                                  ),
                                ),
                                if (locationHint != null)
                                  Text(locationHint!, style: secondary),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Add a map pin'),
                                  value: draft['lat'] != null,
                                  onChanged: (on) => update({
                                    'lat': on ? 2.3414 : null,
                                    'lng': on ? 111.8425 : null,
                                  }),
                                ),
                                if (draft['lat'] != null)
                                  ApproximateLocationMap(
                                    key: ValueKey(('map', mapPosition)),
                                    latitude: draft['lat'],
                                    longitude: draft['lng'],
                                    isInteractive: true,
                                    onLocationChanged: (a, b) =>
                                        update({'lat': a, 'lng': b}),
                                  ),
                                const SizedBox(height: 8),
                                const Text('Priority', style: titleStyle),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    for (final p in ['low', 'normal', 'urgent'])
                                      ChoiceChip(
                                        label: Text(capital(p)),
                                        selected: draft['priority'] == p,
                                        onSelected: (_) =>
                                            update({'priority': p}),
                                      ),
                                  ],
                                ),
                                const Text(
                                  'Urgent is for safety or access risks.',
                                ),
                                const SizedBox(height: 12),
                                field(
                                  'Description (optional)',
                                  (v) => update({'description': v}),
                                  initial: draft['description'],
                                  lines: 3,
                                  limit: 3000,
                                ),
                              ]),
                            if (step == 2) ...[
                              heading('Review your report'),
                              panel([
                                infoLine(
                                  Icons.category_outlined,
                                  categories.firstWhere(
                                    (c) => c['id'] == draft['category_id'],
                                  )['name'],
                                ),
                                heading(draft['title']),
                                infoLine(
                                  Icons.place_outlined,
                                  "Zone ${draft['zone']} · ${draft['location_desc']}",
                                ),
                                infoLine(
                                  Icons.flag_outlined,
                                  "${capital(draft['priority'])} priority",
                                ),
                                infoLine(
                                  Icons.photo_outlined,
                                  files.isEmpty
                                      ? 'No photos attached'
                                      : "${files.length} ${files.length == 1 ? 'photo' : 'photos'} attached",
                                ),
                                if (draft['lat'] != null)
                                  Text(
                                    "Pin · ${draft['lat']}, ${draft['lng']}",
                                  ),
                                if ((draft['description'] ?? '').isNotEmpty)
                                  Text(draft['description']),
                              ]),
                            ],
                            if (step != 1)
                              for (final f in files)
                                Column(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.file(
                                          File(f.path),
                                          height: 160,
                                          errorBuilder: (_, _, _) => problem(
                                            'Photo unavailable. Remove it and attach it again.',
                                          ),
                                        ),
                                      ),
                                    ),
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
                            if (compact) footer,
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!compact) footer,
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget category(Data c, bool wide) {
    final selected = draft['category_id'] == c['id'];
    final icon = switch (c['name']) {
      'Lighting' => Icons.lightbulb_outline,
      'Garbage Collection' => Icons.delete_outline,
      'Public Facility' => Icons.apartment,
      'Noise Disturbance' => Icons.volume_up_outlined,
      'Leak / Plumbing & Electrical' => Icons.plumbing,
      'Cleaning' => Icons.cleaning_services_outlined,
      'Masonry / Odd-job' => Icons.handyman_outlined,
      _ => Icons.more_horiz,
    };
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? blue : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? blue : line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            update({'category_id': c['id']});
            if (error == 'Select a category.') setState(() => error = '');
          },
          child: Container(
            constraints: BoxConstraints(minHeight: wide ? 80 : 56),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.check_circle_outline : icon,
                  color: selected ? Colors.white : blue,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    c['name'],
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SubmissionDialog extends StatefulWidget {
  final Future<Data> Function(ValueChanged<double> progress) submit;
  const _SubmissionDialog(this.submit);
  @override
  State<_SubmissionDialog> createState() => _SubmissionDialogState();
}

class _SubmissionDialogState extends State<_SubmissionDialog> {
  double? progress;
  Data? ticket;
  String? failure;
  int attempt = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) send();
    });
  }

  Future<void> send() async {
    final current = ++attempt;
    setState(() {
      failure = null;
      progress = null;
    });
    try {
      final result = await foreground(
        context,
        widget.submit((fraction) {
          if (mounted &&
              current == attempt &&
              failure == null &&
              ticket == null) {
            setState(() => progress = fraction);
          }
        }),
      );
      if (mounted) setState(() => ticket = result);
    } catch (e) {
      if (mounted) setState(() => failure = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = ticket != null;
    final queued = ticket?['id']?.toString() == '0';
    final failed = failure != null;
    final waiting = progress == 1;
    final title = queued
        ? 'Report saved offline'
        : done
        ? 'Report submitted'
        : failed
        ? 'Submission not confirmed'
        : waiting
        ? 'Waiting for confirmation'
        : progress == null
        ? 'Preparing report'
        : 'Uploading report';
    return PopScope(
      canPop: failed,
      child: AlertDialog(
        scrollable: true,
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TweenAnimationBuilder<double>(
                key: ValueKey((done, failed)),
                duration: Duration(milliseconds: reduced(context) ? 0 : 550),
                tween: Tween(begin: .6, end: 1),
                curve: Curves.easeOutBack,
                builder: (_, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: CircleAvatar(
                  radius: 32,
                  backgroundColor: failed
                      ? const Color(0xfffee2e2)
                      : done
                      ? const Color(0xffdcfce7)
                      : tint,
                  child: done && !queued
                      ? const _CompletionMark()
                      : Icon(
                          failed
                              ? Icons.cloud_off_outlined
                              : done
                              ? Icons.cloud_queue_outlined
                              : Icons.cloud_upload_outlined,
                          size: 34,
                          color: failed
                              ? danger
                              : done
                              ? const Color(0xff166534)
                              : blue,
                        ),
                ),
              ),
              const SizedBox(height: 18),
              Semantics(
                liveRegion: true,
                child: Text(
                  title,
                  style: titleStyle,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 10),
              if (failed) ...[
                Text(failure!, style: secondary, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                const Text(
                  'Your draft is still available. Retry to check this submission.',
                  style: secondary,
                  textAlign: TextAlign.center,
                ),
              ] else if (queued)
                const Text(
                  'It will send automatically once MyHanns is back online.',
                  style: secondary,
                  textAlign: TextAlign.center,
                )
              else if (done) ...[
                SelectableText(
                  ticket!['ticket_no'],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: blue,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Track updates in My reports.',
                  style: secondary,
                  textAlign: TextAlign.center,
                ),
              ] else
                Text(
                  waiting
                      ? 'Checking that your report was saved.'
                      : progress == null
                      ? 'Getting your details and photos ready.'
                      : '${(progress! * 100).floor()}% sent',
                  style: secondary,
                  textAlign: TextAlign.center,
                ),
              if (!failed) ...[
                const SizedBox(height: 22),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    backgroundColor: line,
                    color: done ? const Color(0xff15803d) : blue,
                    value: done
                        ? 1
                        : waiting || progress == null
                        ? (reduced(context) ? 0 : null)
                        : progress,
                    semanticsLabel: title,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: done
            ? [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () =>
                        Navigator.pop(context, ticket!['id'].toString()),
                    child: Text(queued ? 'Go to My reports' : 'View report'),
                  ),
                ),
              ]
            : failed
            ? [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Edit draft'),
                ),
                FilledButton(onPressed: send, child: const Text('Retry')),
              ]
            : null,
      ),
    );
  }
}
