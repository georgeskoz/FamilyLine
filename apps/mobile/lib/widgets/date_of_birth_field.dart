import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
import '../l10n/l10n.dart';

/// Stored format shared with the website, e.g. 1956-03-14.
String formatDateOfBirth(DateTime date) => DateFormat('yyyy-MM-dd', 'en').format(date);

/// Tap-to-choose date of birth, so nobody has to type a date format.
class DateOfBirthField extends StatelessWidget {
  const DateOfBirthField({
    super.key,
    required this.value,
    required this.onChanged,
    this.helperText,
  });

  /// `yyyy-MM-dd`, or empty when not chosen yet.
  final String value;
  final ValueChanged<String> onChanged;
  final String? helperText;

  Future<void> _pick(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final first = DateTime(now.year - 120);
    var initial = DateTime.tryParse(value) ?? DateTime(now.year - 40);
    if (initial.isBefore(first) || initial.isAfter(now)) {
      initial = DateTime(now.year - 40);
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: now,
      initialDatePickerMode: DatePickerMode.year,
      helpText: l10n.chooseTheYearThenTheDay,
    );
    if (picked != null) onChanged(formatDateOfBirth(picked));
  }

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse(value);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => _pick(context),
        borderRadius: BorderRadius.circular(8),
        child: InputDecorator(
          isEmpty: date == null,
          decoration: InputDecoration(
            labelText: l10n.dateOfBirth,
            helperText: helperText,
            helperMaxLines: 2,
            suffixIcon: const Icon(Icons.calendar_today, color: AppColors.primary),
          ),
          child: date == null
              ? null
              : Text(
                  DateFormat.yMMMMd().format(date),
                  style: const TextStyle(fontSize: 16),
                ),
        ),
      ),
    );
  }
}
