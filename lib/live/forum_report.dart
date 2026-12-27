part of 'resident.dart';

const _reportCategories = {
  'spam': 'Spam',
  'harassment': 'Harassment',
  'inappropriate': 'Inappropriate content',
  'personal_information': 'Personal information',
  'other': 'Other',
};

class _ForumReportDialog extends StatefulWidget {
  final ResidentApi api;
  final String postId;

  const _ForumReportDialog({required this.api, required this.postId});

  @override
  State<_ForumReportDialog> createState() => _ForumReportDialogState();
}

class _ForumReportDialogState extends State<_ForumReportDialog> {
  String? category;
  String description = '', error = '';
  bool sending = false;

  Future<void> submit() async {
    if (sending || category == null || description.trim().isEmpty) return;
    setState(() {
      sending = true;
      error = '';
    });
    try {
      await foreground(
        context,
        widget.api.call(
          '/forum/${widget.postId}/report',
          data: {'category': category, 'description': description.trim()},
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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !sending,
    child: AlertDialog(
      title: _dismissibleTitle(context, 'Report message', busy: sending),
      titlePadding: _dismissibleTitlePadding,
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Choose a category and tell management what happened.',
              style: secondary,
            ),
            const SizedBox(height: 16),
            PopupMenuButton<String>(
              tooltip: 'Choose report category',
              enabled: !sending,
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
                  math.max(100, MediaQuery.sizeOf(context).width - 80),
                ),
              ),
              onSelected: (value) => setState(() => category = value),
              itemBuilder: (_) => [
                for (final entry in _reportCategories.entries)
                  PopupMenuItem(
                    value: entry.key,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: category == entry.key ? blue : Colors.white,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        entry.value,
                        style: TextStyle(
                          color: category == entry.key ? Colors.white : muted,
                        ),
                      ),
                    ),
                  ),
              ],
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Category',
                  suffixIcon: Icon(Icons.arrow_drop_down),
                ),
                child: Text(
                  _reportCategories[category] ?? 'Select a category',
                  style: secondary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            AbsorbPointer(
              absorbing: sending,
              child: field(
                'Description',
                (value) => setState(() => description = value),
                lines: 3,
                limit: 500,
              ),
            ),
            if (error.isNotEmpty) problem(error),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: sending || category == null || description.trim().isEmpty
              ? null
              : submit,
          child: Text(sending ? 'Sending…' : 'Send report'),
        ),
      ],
    ),
  );
}
