import 'package:flutter/material.dart';

Future<TimeOfDay?> chooseClock(
  BuildContext context,
  DateTime? initial, {
  String title = 'Время напоминания',
}) => showTimePicker(
  context: context,
  initialTime: initial == null
      ? const TimeOfDay(hour: 9, minute: 0)
      : TimeOfDay.fromDateTime(initial),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
    child: child!,
  ),
  helpText: title,
  cancelText: 'Отмена',
  confirmText: 'Готово',
  hourLabelText: 'Часы',
  minuteLabelText: 'Минуты',
);
