import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart' show DioException, Options;

/// 屏蔽机构认证（蓝标）UP。
///
/// 视频列表接口本身不带 UP 的认证信息，因此按页批量查询用户名片。
/// 个人认证（黄标）不处理；未登录或查询失败时放行。
abstract final class OfficialVerifyFilter {
  static const int _batchSize = 50;
  static const Duration _cacheTtl = Duration(hours: 24);
  static const int _cacheLimit = 5000;
  static final Map<int, ({bool isBlue, DateTime expires})> _cache = {};
  static final Map<String, Future<Set<int>>> _inFlight = {};
  static DateTime? _cooldownUntil;

  static bool get enabled => Pref.blockBlueVerifiedUp;

  static bool isBlueType(int? type) => type == 1;

  static bool isBlueOfficial(int? type) => enabled && isBlueType(type);

  static Future<List<T>> filterList<T>(
    Iterable<T> items,
    int? Function(T item) midOf,
  ) async {
    final list = items.toList();
    if (list.isEmpty || !enabled || !Accounts.main.isLogin) {
      return list;
    }
    final mids = <int>{};
    for (final item in list) {
      final mid = midOf(item);
      if (mid != null && mid > 0) {
        mids.add(mid);
      }
    }
    if (mids.isEmpty) return list;
    final blue = await blueMids(mids);
    if (blue.isEmpty) return list;
    return list.where((item) {
      final mid = midOf(item);
      return mid == null || !blue.contains(mid);
    }).toList();
  }

  static Future<bool> isBlue(int? mid) async {
    if (mid == null || mid <= 0 || !enabled || !Accounts.main.isLogin) {
      return false;
    }
    return (await blueMids([mid])).contains(mid);
  }

  static Future<Set<int>> blueMids(Iterable<int> mids) async {
    final blue = <int>{};
    if (!enabled || !Accounts.main.isLogin) return blue;
    final now = DateTime.now();
    final pending = <int>{};
    for (final mid in mids) {
      if (mid <= 0) continue;
      final cached = _cache[mid];
      if (cached != null && cached.expires.isAfter(now)) {
        if (cached.isBlue) {
          blue.add(mid);
        }
      } else {
        pending.add(mid);
      }
    }
    if (pending.isEmpty || _inCooldown()) return blue;
    final ids = pending.toList();
    for (var i = 0; i < ids.length; i += _batchSize) {
      final end = i + _batchSize > ids.length ? ids.length : i + _batchSize;
      final batch = ids.sublist(i, end);
      final key = batch.join(',');
      final future = _inFlight[key] ??= _fetch(batch).whenComplete(() {
        _inFlight.remove(key);
      });
      blue.addAll(await future);
      if (_inCooldown()) break;
    }
    return blue;
  }

  static Future<Set<int>> _fetch(List<int> mids) async {
    try {
      final res = await Request().get(
        Api.memberCards,
        queryParameters: {'uids': mids.join(',')},
        options: Options(
          headers: {'user-agent': BrowserUa.pc},
          extra: {'account': Accounts.main},
        ),
      );
      final data = res.data;
      if (data is! Map) return const {};
      final code = data['code'];
      if (code == 0) {
        final cards = data['data'];
        if (cards is! Map) return const {};
        final expires = DateTime.now().add(_cacheTtl);
        final blue = <int>{};
        for (final entry in cards.entries) {
          final mid = int.tryParse('${entry.key}');
          final card = entry.value;
          if (mid == null || card is! Map) continue;
          final official = card['official'];
          final rawType = official is Map ? official['type'] : null;
          final type = rawType is num
              ? rawType.toInt()
              : rawType is String
              ? int.tryParse(rawType)
              : null;
          if (type == null) continue;
          final isBlue = isBlueType(type);
          _cache[mid] = (isBlue: isBlue, expires: expires);
          if (isBlue) blue.add(mid);
        }
        _trimCache();
        return blue;
      }
      if (code == -412 || code == -509) {
        _cooldownUntil = DateTime.now().add(const Duration(minutes: 2));
      } else if (code == -101) {
        _cooldownUntil = DateTime.now().add(const Duration(seconds: 30));
      }
      return const {};
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      _cooldownUntil = DateTime.now().add(
        code == 412 || code == 429
            ? const Duration(minutes: 2)
            : const Duration(seconds: 30),
      );
      return const {};
    } catch (_) {
      _cooldownUntil = DateTime.now().add(const Duration(seconds: 30));
      return const {};
    }
  }

  static bool _inCooldown() => _cooldownUntil?.isAfter(DateTime.now()) ?? false;

  static void _trimCache() {
    if (_cache.length <= _cacheLimit) return;
    final now = DateTime.now();
    _cache.removeWhere((_, e) => e.expires.isBefore(now));
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }
}
