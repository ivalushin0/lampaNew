import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Обновление приложения по воздуху из GitHub Releases репозитория.
/// Сборка в GitHub Actions публикует релиз с тегом `app-v<номер сборки>` и файлом lamp.apk.
class AppUpdate {
  const AppUpdate({required this.build, required this.version, required this.apkUrl, required this.notes});
  final int build;
  final String version;
  final String apkUrl;
  final String notes;
}

class UpdateCheck {
  const UpdateCheck({this.update, this.error, required this.currentVersion});
  final AppUpdate? update;
  final String? error;
  final String currentVersion;
}

class Updater {
  static const repo = 'ivalushin0/lampaNew';

  /// Ищет релиз новее установленной версии.
  static Future<UpdateCheck> check({http.Client? client}) async {
    final info = await PackageInfo.fromPlatform();
    // при сборке APK под отдельные процессоры Android добавляет к номеру сборки 1000 * номер архитектуры
    final current = (int.tryParse(info.buildNumber) ?? 0) % 1000;
    final abi = await _abi();
    final currentVersion = '${info.version} (${info.buildNumber})';
    final c = client ?? http.Client();
    try {
      final r = await c
          .get(Uri.parse('https://api.github.com/repos/$repo/releases?per_page=10'), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 404) {
        return UpdateCheck(currentVersion: currentVersion, error: 'Репозиторий приватный: приложение не видит обновления, пока он не станет публичным');
      }
      if (r.statusCode != 200) return UpdateCheck(currentVersion: currentVersion, error: 'GitHub ответил ошибкой ${r.statusCode}');
      final update = pickUpdate(jsonDecode(r.body) as List<dynamic>, current, abi: abi);
      return UpdateCheck(currentVersion: currentVersion, update: update);
    } catch (e) {
      return UpdateCheck(currentVersion: currentVersion, error: 'Нет связи с GitHub');
    } finally {
      if (client == null) c.close();
    }
  }

  /// Выбирает самый новый релиз приложения (тег app-vN) с номером сборки больше текущего.
  static Future<String?> _abi() async {
    try {
      return await OtaUpdate().getAbi();
    } catch (_) {
      return null;
    }
  }

  /// Файл APK под процессор телефона: lamp-arm64-v8a.apk, lamp-armeabi-v7a.apk, lamp-x86_64.apk; иначе любой APK.
  static Map<String, dynamic>? _assetFor(List<Map<String, dynamic>> apks, String? abi) {
    if (apks.isEmpty) return null;
    if (abi != null) {
      final exact = apks.where((a) => a['name'] == 'lamp-$abi.apk').firstOrNull;
      if (exact != null) return exact;
    }
    return apks.where((a) => a['name'] == 'lamp-arm64-v8a.apk').firstOrNull ?? apks.first;
  }

  static AppUpdate? pickUpdate(List<dynamic> releases, int currentBuild, {String? abi}) {
    AppUpdate? best;
    for (final r in releases.cast<Map<String, dynamic>>()) {
      if (r['draft'] == true || r['prerelease'] == true) continue;
      final m = RegExp(r'^app-v(\d+)$').firstMatch(r['tag_name'] as String? ?? '');
      if (m == null) continue;
      final build = int.parse(m.group(1)!);
      if (build <= currentBuild || (best != null && build <= best.build)) continue;
      final assets = (r['assets'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final apk = _assetFor(assets.where((a) => (a['name'] as String? ?? '').endsWith('.apk')).toList(), abi);
      if (apk == null) continue;
      best = AppUpdate(
        build: build,
        version: r['name'] as String? ?? 'сборка $build',
        apkUrl: apk['browser_download_url'] as String,
        notes: (r['body'] as String? ?? '').trim(),
      );
    }
    return best;
  }
}
