import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tokengine 登录的原生通道（android …/tokengine/TokenginePlugin.kt）。
///
/// 通道只承载登录编排与会话读取；把 Tokengine 注册成本机 DSH 自定义
/// provider 的逻辑在 tokengine_provision.dart（需要一条引擎连接）。
class TokengineAccount {
  const TokengineAccount({
    required this.loggedIn,
    this.name = '',
    this.avatarUrl,
    this.endpoint = '',
    this.modelCount = 0,
  });

  static TokengineAccount fromMap(Map<Object?, Object?> map) {
    final avatar = (map['avatar_url'] as String?)?.trim() ?? '';
    return TokengineAccount(
      loggedIn: map['logged_in'] == true,
      name: (map['name'] as String?) ?? '',
      avatarUrl: avatar.isEmpty ? null : avatar,
      endpoint: (map['endpoint'] as String?) ?? '',
      modelCount: (map['model_count'] as int?) ?? 0,
    );
  }

  final bool loggedIn;

  /// 「我的」页展示用的可读名（昵称、手机号或 Tokengine）。
  final String name;
  final String? avatarUrl;
  final String endpoint;
  final int modelCount;
}

/// 原生会话文件（tokengine/session.json）：注入 provider 所需的凭据与模型名单。
class TokengineSession {
  const TokengineSession({
    required this.apiKey,
    required this.baseUrl,
    required this.models,
    required this.contextWindows,
  });

  static TokengineSession? fromMap(Map<Object?, Object?> map) {
    final apiKey = (map['api_key'] as String?)?.trim() ?? '';
    final baseUrl = (map['base_url'] as String?)?.trim() ?? '';
    final models = [
      for (final model in (map['models'] as List<Object?>? ?? const []))
        if (model is String && model.trim().isNotEmpty) model.trim(),
    ];
    if (apiKey.isEmpty || baseUrl.isEmpty || models.isEmpty) return null;
    final windows = <String, int>{
      for (final entry in ((map['model_context_windows'] as Map<Object?, Object?>?) ?? const {}).entries)
        if (entry.key is String && entry.value is int) entry.key as String: entry.value as int,
    };
    return TokengineSession(apiKey: apiKey, baseUrl: baseUrl, models: models, contextWindows: windows);
  }

  final String apiKey;
  final String baseUrl;
  final List<String> models;
  final Map<String, int> contextWindows;
}

class TokengineBridge {
  static const _methods = MethodChannel('tokengine/auth');
  static const _events = EventChannel('tokengine/auth/events');

  /// 登录结果事件：``{ event: 'result', ok, message, models }``。
  Stream<Map<Object?, Object?>> events() => _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => Map<Object?, Object?>.from(event as Map));

  Future<TokengineAccount> status() async {
    final map = await _methods.invokeMapMethod<Object?, Object?>('status');
    return TokengineAccount.fromMap(map ?? const {});
  }

  /// 启动一次登录（原生侧打开系统浏览器）；结果经 [events] 送回。
  Future<void> login() => _methods.invokeMethod<void>('login');

  /// 退出登录：清掉原生会话，随后由状态层刷新登录态。
  Future<void> logout() => _methods.invokeMethod<void>('logout');

  /// 当前会话；未登录返回 null。
  Future<TokengineSession?> readSession() async {
    final map = await _methods.invokeMapMethod<Object?, Object?>('session');
    return map == null ? null : TokengineSession.fromMap(map);
  }
}

final tokengineBridgeProvider = Provider<TokengineBridge>((ref) => TokengineBridge());
