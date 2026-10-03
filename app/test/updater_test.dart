import 'package:flutter_test/flutter_test.dart';
import 'package:lamp_app/core/updater.dart';

Map<String, dynamic> rel(String tag, {bool apk = true, bool draft = false}) => {
  'tag_name': tag,
  'name': 'Лампа $tag',
  'draft': draft,
  'prerelease': false,
  'body': 'что нового',
  'assets': apk
      ? [
          {'name': 'lamp.apk', 'browser_download_url': 'https://example/$tag/lamp.apk'},
        ]
      : [],
};

void main() {
  test('выбирается самый новый релиз приложения новее текущего', () {
    final u = Updater.pickUpdate([rel('app-v5'), rel('app-v12'), rel('app-v9'), rel('firmware-v40')], 7)!;
    expect(u.build, 12);
    expect(u.apkUrl, 'https://example/app-v12/lamp.apk');
  });

  test('нет обновления, если версия последняя, релиз без APK или черновик', () {
    expect(Updater.pickUpdate([rel('app-v7')], 7), isNull);
    expect(Updater.pickUpdate([rel('app-v8', apk: false)], 7), isNull);
    expect(Updater.pickUpdate([rel('app-v8', draft: true)], 7), isNull);
  });
}
