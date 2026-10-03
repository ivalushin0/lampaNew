import 'package:flutter/material.dart';

/// Инструкция по кнопке лампы и скрытым командам. Сверено с firmware/gunner47_v2.87in1 (button.ino, parsing.ino, wifi.ino).
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Кнопка лампы')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Text(
            'Точки - короткие нажатия, полоса - удержание. Между нажатиями не больше полсекунды.',
            style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const _Section('Каждый день', Icons.wb_sunny_rounded),
          const _Gesture(clicks: 1, title: 'Включить или выключить', text: 'Во время рассвета - выключить будильник'),
          const _Gesture(clicks: 2, title: 'Следующий эффект'),
          const _Gesture(clicks: 3, title: 'Предыдущий эффект'),
          const _Gesture(
            clicks: 0,
            hold: true,
            title: 'Яркость',
            text: 'Держите, пока не станет как нужно. Следующее удержание меняет направление: ярче или темнее',
          ),
          const _Gesture(clicks: 1, hold: true, title: 'Скорость эффекта'),
          const _Gesture(clicks: 2, hold: true, title: 'Масштаб эффекта', text: 'Что он меняет в каждом эффекте - написано в приложении под ползунком'),
          const _Section('На выключенной лампе', Icons.bedtime_rounded),
          const _Gesture(
            clicks: 2,
            title: 'Включить с таймером сна',
            text: 'Лампа мигнёт синим и выключится сама через время, заданное в приложении (Будильник → Таймер сна)',
          ),
          const _Gesture(clicks: 0, hold: true, title: 'Белый свет', text: 'Включает лампу в режиме «Белый свет»'),
          const _Section('Информация', Icons.info_rounded),
          const _Gesture(clicks: 5, title: 'Показать IP-адрес', text: 'Бегущей строкой. Пригодится, если приложение не находит лампу'),
          const _Gesture(clicks: 6, title: 'Показать время'),
          const _Section('Сеть и сброс', Icons.restart_alt_rounded),
          const _Gesture(
            clicks: 7,
            title: 'Режим сети',
            text: 'Переключает: клиент домашнего Wi-Fi ↔ своя сеть лампы без роутера. Лампа мигнёт красным и перезагрузится',
          ),
          const _Gesture(clicks: 3, hold: true, holdSeconds: 5, title: 'Сбросить пароль', text: 'Лампа мигнёт белым 3 раза. Остальные настройки не меняются'),
          const _Gesture(
            clicks: 4,
            hold: true,
            holdSeconds: 10,
            title: 'Полный сброс',
            text:
                'Стирает Wi-Fi, пароль, будильники, Google Home и настройки эффектов. Лампа мигнёт красным 5 раз и станет как новая: создаст сеть «LedLamp 1»',
            danger: true,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Кнопка не работает, если лампа заблокировала её при включении (кнопку держали или она не подключена). Переподключите питание.',
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ),
          const _Section('Что значат вспышки', Icons.flare_rounded),
          const _Flash(Colors.amber, 'Жёлтая', 'Лампа ждёт настройки Wi-Fi: создала сеть «LedLamp 1»'),
          const _Flash(Colors.lightBlueAccent, 'Синяя', 'Команда выполнена (таймер, время, режим)'),
          const _Flash(Colors.redAccent, 'Красная', 'Ошибка команды или смена режима сети с перезагрузкой'),
          const _Flash(Colors.white, '3 белых', 'Пароль сброшен'),
          const _Flash(Colors.red, '5 красных', 'Полный сброс выполнен'),
          const _Flash(
            Colors.deepOrange,
            'Бегущие точки в нижнем ряду',
            'Жёлтые - лампа ждёт настройки Wi-Fi. Красные или синие - лампа не знает время (нет интернета или своя сеть лампы), время передаст приложение',
          ),
          const _Section('Скрытые команды', Icons.terminal_rounded),
          Text(
            'Команды лампы, которые раньше отправляли текстом. В этом приложении все они - кнопки и переключатели:',
            style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          const _Command('TXT-time=ЧЧ:ММ Д', 'Установить время', 'Автоматически при подключении (Ещё → Время с телефона)'),
          const _Command('TXT-esp_mode=0 / 1', 'Режим сети: своя сеть / домашний Wi-Fi', 'Ещё → Режим сети'),
          const _Command('TXT-reset=wifi', 'Забыть домашний Wi-Fi', 'Ещё → Сервис'),
          const _Command('TXT-reset=effects', 'Вернуть заводские настройки всех эффектов', 'Ещё → Сервис'),
          const _Command('TXT-random=on / off', 'Случайные настройки эффектов в режиме «Цикл»', 'Ещё → Сервис'),
          const _Command('TXT-alarm3=07:25, TXT-alarm3=on', 'Будильник на среду и его включение', 'Будильник'),
          const _Command('TXT-dawn=15', 'Длительность рассвета, минут', 'Будильник → Длительность рассвета'),
          const _Command('TXT-timer=30, TXT-timer=off', 'Таймер выключения, минут', 'Будильник → Таймер сна'),
          const _Command('TXT-любой текст', 'Текст бегущей строки', 'Ещё → Сервис → Бегущая строка'),
          const _Command('WIFI_SCAN, WIFI_SET', 'Поиск сетей и подключение к Wi-Fi', 'Ещё → Подключить к другому Wi-Fi'),
          const _Command('FACTORY_RESET', 'Полный сброс', 'Ещё → Сервис → Полный сброс'),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.icon);
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
      child: Row(
        children: [
          Icon(icon, color: t.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: t.textTheme.titleLarge)),
        ],
      ),
    );
  }
}

/// Карточка жеста: слева - схема нажатий (точки и полоса удержания), справа - что произойдёт.
class _Gesture extends StatelessWidget {
  const _Gesture({required this.clicks, required this.title, this.text, this.hold = false, this.holdSeconds, this.danger = false});
  final int clicks;
  final bool hold;
  final int? holdSeconds;
  final String title;
  final String? text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final fg = danger ? t.colorScheme.onErrorContainer : t.colorScheme.onSurface;
    final accent = danger ? t.colorScheme.error : t.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        color: danger ? t.colorScheme.errorContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 96,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (var i = 0; i < clicks; i++)
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                          ),
                        if (hold)
                          Container(
                            width: 40,
                            height: 14,
                            decoration: BoxDecoration(color: accent.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(7)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [if (clicks > 0) '$clicks ${_word(clicks)}', if (hold) holdSeconds != null ? 'держать $holdSeconds с' : 'держать'].join(' + '),
                      style: t.textTheme.labelMedium?.copyWith(color: fg),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.textTheme.titleMedium?.copyWith(color: fg)),
                    if (text != null) ...[
                      const SizedBox(height: 4),
                      Text(text!, style: t.textTheme.bodyMedium?.copyWith(color: danger ? fg : t.colorScheme.onSurfaceVariant)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _word(int n) => n == 1 ? 'нажатие' : (n < 5 ? 'нажатия' : 'нажатий');
}

class _Flash extends StatelessWidget {
  const _Flash(this.color, this.title, this.text);
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 10)],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '$title. ', style: t.textTheme.titleSmall),
                  TextSpan(
                    text: text,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Command extends StatelessWidget {
  const _Command(this.command, this.what, this.where);
  final String command;
  final String what;
  final String where;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(what, style: t.textTheme.titleSmall),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: t.colorScheme.primary),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(where, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.primary)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                command,
                style: t.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', color: t.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
