import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';

/// Result returned by [showCreateCollectionDialog].
class CreateCollectionInput {
  const CreateCollectionInput({required this.name, required this.public});

  final String name;
  final bool public;
}

/// Opens a dialog prompting for a collection name and public/private switch
/// (defaults to private).
Future<CreateCollectionInput?> showCreateCollectionDialog(
  BuildContext context,
) {
  return showDialog<CreateCollectionInput>(
    context: context,
    builder: (ctx) => const _CreateCollectionDialog(),
  );
}

class _CreateCollectionDialog extends StatefulWidget {
  const _CreateCollectionDialog();

  @override
  State<_CreateCollectionDialog> createState() =>
      _CreateCollectionDialogState();
}

class _CreateCollectionDialogState extends State<_CreateCollectionDialog> {
  final _controller = TextEditingController();
  bool _public = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(
      CreateCollectionInput(name: trimmed, public: _public),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final canSubmit = _controller.text.trim().isNotEmpty;

    return AlertDialog(
      title: Text(l10n.collection_new),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('create-collection-name-field'),
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: l10n.collection_name_hint,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            key: const ValueKey('create-collection-public-switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.collection_public),
            value: _public,
            onChanged: (value) => setState(() => _public = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('create-collection-submit-btn'),
          onPressed: canSubmit ? _submit : null,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
