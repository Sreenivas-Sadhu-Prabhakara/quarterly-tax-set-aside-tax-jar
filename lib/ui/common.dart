import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/dates.dart';
import '../domain/money.dart';

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Hands a file to the system share sheet — the user picks where it goes
/// (calendar, files, email). This app sends nothing itself. Where sharing is
/// not available the text goes to the clipboard instead.
Future<void> shareFile(
  BuildContext context, {
  required String name,
  required String mimeType,
  required String content,
}) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile.fromData(
            Uint8List.fromList(utf8.encode(content)),
            mimeType: mimeType,
            name: name,
          ),
        ],
        fileNameOverrides: <String>[name],
      ),
    );
  } on Exception {
    await Clipboard.setData(ClipboardData(text: content));
    if (context.mounted) {
      showMessage(context, 'Sharing is not available here, so $name was copied');
    }
  }
}

/// A text field for an amount of money in [currency].
class MoneyField extends StatelessWidget {
  const MoneyField({
    required this.controller,
    required this.label,
    required this.currency,
    this.helper,
    this.error,
    this.onChanged,
    this.autofocus = false,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final Currency currency;
  final String? helper;
  final String? error;
  final ValueChanged<String>? onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
      ],
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        prefixText: '${currency.symbol} ',
        helperText: helper,
        errorText: error,
      ),
    );
  }
}

/// A row showing a date, which opens the platform date picker when tapped.
class DateRow extends StatelessWidget {
  const DateRow({
    required this.label,
    required this.day,
    required this.onChanged,
    super.key,
  });

  final String label;
  final Day day;
  final ValueChanged<Day> onChanged;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
      icon: const Icon(Icons.event),
      label: Text('$label: ${day.label}'),
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: DateTime(day.year, day.month, day.day),
          firstDate: DateTime(day.year - 5),
          lastDate: DateTime(day.year + 2, 12, 31),
        );
        if (picked != null) onChanged(Day.fromDateTime(picked));
      },
    );
  }
}

/// The frame every entry sheet shares: a title, scrolling content that stays
/// above the keyboard, and one primary button.
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    required this.title,
    required this.children,
    required this.action,
    required this.onAction,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              for (final child in children) ...<Widget>[
                child,
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 4),
              FilledButton(onPressed: onAction, child: Text(action)),
            ],
          ),
        ),
      ),
    );
  }
}
