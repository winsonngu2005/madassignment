part of 'resident.dart';

Widget _avatar(String name) => CircleAvatar(
  radius: 17,
  backgroundColor: tint,
  foregroundColor: blue,
  child: Text(
    name.trim().characters.firstOrNull?.toUpperCase() ?? '?',
    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
  ),
);

class _ReplySheet extends StatefulWidget {
  final Data post, user;
  final List<Data> replies;
  final ResidentApi api;
  final Widget Function(Data, VoidCallback) moderation;
  const _ReplySheet(
    this.post,
    this.user,
    this.replies,
    this.api,
    this.moderation,
  );
  @override
  State<_ReplySheet> createState() => _ReplySheetState();
}

class _ReplySheetState extends State<_ReplySheet> {
  final text = TextEditingController();
  late final replies = [...widget.replies];
  bool sending = false;
  String error = '';
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final body = text.text.trim();
    if (sending || body.isEmpty) return;
    setState(() {
      sending = true;
      error = '';
    });
    try {
      await foreground(
        context,
        widget.api.call(
          "/forum/${widget.post['id']}/reply",
          data: {'body': body},
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          sending = false;
          error = e.toString();
        });
      }
    }
  }

  Widget comment(Data data, {bool author = false}) => Padding(
    padding: EdgeInsets.fromLTRB(author ? 16 : 34, 10, 16, 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _avatar(data['name']),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data['name'],
                style: secondary.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              if (author)
                Text(
                  data['title'],
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              Text(
                data['body'],
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
              const SizedBox(height: 4),
              Text(
                localTime(data['created_at']),
                style: secondary.copyWith(fontSize: 12),
              ),
            ],
          ),
        ),
        if (!author)
          widget.moderation(data, () {
            if (mounted)
              setState(
                () => replies.removeWhere((reply) => reply['id'] == data['id']),
              );
          }),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final count = replies.length;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final available = math.max(
      0.0,
      MediaQuery.sizeOf(context).height - keyboard,
    );
    final compact = available < 340;
    return PopScope(
      canPop: !sending,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: compact
                ? available
                : available * (keyboard > 0 ? 0.84 : 0.72),
            child: Column(
              children: [
                if (!compact)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragEnd: (details) {
                      if (!sending && (details.primaryVelocity ?? 0) > 220) {
                        Navigator.pop(context);
                      }
                    },
                    child: Column(
                      children: [
                        const SizedBox(height: 10),
                        Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: line,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        Row(
                          children: [
                            const SizedBox(width: 48),
                            Expanded(
                              child: Text(
                                count == 0
                                    ? 'Replies'
                                    : count == 1
                                    ? '1 reply'
                                    : '$count replies',
                                textAlign: TextAlign.center,
                                style: titleStyle.copyWith(fontSize: 16),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close replies',
                              onPressed: sending
                                  ? null
                                  : () => Navigator.pop(context),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (compact && error.isNotEmpty) problem(error),
                      comment(widget.post, author: true),
                      if (count == 0)
                        const Padding(
                          padding: EdgeInsets.all(22),
                          child: Text(
                            'Be the first to reply.',
                            style: secondary,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      for (final reply in replies) comment(reply),
                    ],
                  ),
                ),
                if (!compact && error.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 72),
                    child: SingleChildScrollView(child: problem(error)),
                  ),
                if (sending)
                  LinearProgressIndicator(
                    value: reduced(context) ? 0 : null,
                    semanticsLabel: 'Sending reply',
                  )
                else
                  const Divider(height: 1),
                Padding(
                  key: const ValueKey('composer'),
                  padding: compact
                      ? const EdgeInsets.all(4)
                      : const EdgeInsets.fromLTRB(12, 10, 10, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (compact)
                        IconButton(
                          tooltip: 'Close replies',
                          onPressed: sending
                              ? null
                              : () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: _avatar(widget.user['name']),
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          style: const TextStyle(fontSize: 17),
                          controller: text,
                          readOnly: sending,
                          minLines: 1,
                          maxLines: compact ? 1 : 3,
                          maxLength: 500,
                          decoration: InputDecoration(
                            hintText: "Reply to ${widget.post['name']}…",
                            hintMaxLines: 1,
                            filled: true,
                            fillColor: canvas,
                            counterText: !compact && text.text.length >= 450
                                ? null
                                : '',
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide.none,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(color: blue),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                          ),
                          onChanged: (_) => setState(() => error = ''),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(48),
                        ),
                        tooltip: 'Send reply',
                        onPressed: sending || text.text.trim().isEmpty
                            ? null
                            : send,
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                    ],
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
