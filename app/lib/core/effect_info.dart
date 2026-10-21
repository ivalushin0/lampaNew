import 'package:flutter/material.dart';

enum EffectCategory {
  calm('Спокойные', Icons.bedtime_rounded),
  smooth('Плавные', Icons.waves_rounded),
  fire('Огонь', Icons.local_fire_department_rounded),
  weather('Вода и небо', Icons.water_drop_rounded),
  motion('Движение', Icons.auto_awesome_rounded),
  pulse('Пульс', Icons.graphic_eq_rounded),
  color('Цвет', Icons.palette_rounded),
  other('Прочее', Icons.more_horiz_rounded);

  const EffectCategory(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// Описание эффекта из реестра прошивки (имя, допустимые диапазоны, признак "Масштаб - это цвет").
class EffectInfo {
  const EffectInfo(this.id, this.name, this.speedMin, this.speedMax, this.scaleMin, this.scaleMax, this.scaleIsColor, this.category);

  final int id;
  final String name;
  final int speedMin;
  final int speedMax;
  final int scaleMin;
  final int scaleMax;
  final bool scaleIsColor;
  final EffectCategory category;

  /// Бегущая строка и часы управляются отдельными командами, а не выбором из списка.
  bool get isUtility => id >= 87;

  /// Огонь и свеча горят в своём темпе: в прошивке диапазон скорости у них из одного значения (EFF_FIXED_SPEED).
  bool get hasSpeed => speedMax > speedMin;

  /// У «Белого света» и «Цвета» второй ползунок прошивки - насыщенность цвета, а не скорость.
  bool get speedIsSaturation => id <= 1;
}
