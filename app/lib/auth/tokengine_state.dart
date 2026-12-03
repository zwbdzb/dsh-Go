import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/connection_state.dart';
import 'tokengine_bridge.dart';
import 'tokengine_provision.dart';

/// Tokengine 登录态的 Dart 镜像。事实源在原生侧（android tokengine/session.json）；
/// 这里只读回、发起登录、并在引擎连接出现时触发 provider 注入。
class TokengineState {
  const TokengineState({
    this.loaded = false,
    this.loggedIn = false,
    this.signingIn = false,
    this.name = '',
    this.avatarUrl,
    this.endpoint = '',
    this.lastError = '',
    this.modelCount = 0,
  });

  static const _sentinel = Object();

  final bool loaded;
  final bool loggedIn;
  final bool signingIn;
  final String name;
  final String? avatarUrl;
  final String endpoint;
  final String lastError;
  final int modelCount;

  TokengineState copyWith({
    bool? loaded,
    bool? loggedIn,
    bool? signingIn,
    String? name,
    Object? avatarUrl = _sentinel,
    String? endpoint,
    String? lastError,
    int? modelCount,
  }) => TokengineState(
    loaded: loaded ?? this.loaded,
    loggedIn: loggedIn ?? this.loggedIn,
    signingIn: signingIn ?? this.signingIn,
    name: name ?? this.name,
    avatarUrl: identical(avatarUrl, _sentinel) ? this.avatarUrl : avatarUrl as String?,
    endpoint: endpoint ?? this.endpoint,
    lastError: lastError ?? this.lastError,
    modelCount: modelCount ?? this.modelCount,
  );
}

class TokengineController extends Notifier<TokengineState> {
  @override
  TokengineState build() {
    final subscription = ref.read(tokengineBridgeProvider).events().listen(_onEvent);
    ref.onDispose(subscription.cancel);
    // 本机引擎连上后（首启引导、之后每次启动）把 Tokengine 注入成 provider。
    ref.listen(localConnectionProvider, (_, next) {
      if (next.value != null && state.loggedIn) {
        unawaited(provisionTokengine(ref).catchError((Object _) {}));
      }
    });
    unawaited(_refresh());
    return const TokengineState();
  }

  Future<void> _refresh() async {
    try {
      final account = await ref.read(tokengineBridgeProvider).status();
      if (!ref.mounted) return;
      state = state.copyWith(
        loaded: true,
        loggedIn: account.loggedIn,
        name: account.name,
        avatarUrl: account.avatarUrl,
        endpoint: account.endpoint,
        modelCount: account.modelCount,
        // 登录刚完成的事件也走这里：签入中只在引擎侧仍无会话时保持。
        signingIn: state.signingIn && !account.loggedIn,
      );
    } catch (_) {
      // 原生侧不可达（测试环境或插件缺失）：停在未登录，登录页给出重试。
      if (ref.mounted) state = state.copyWith(loaded: true);
    }
  }

  /// 启动一次登录：原生侧打开系统浏览器，结果经事件流回到 [_onEvent]。
  Future<void> signIn() async {
    if (state.signingIn || state.loggedIn) return;
    state = state.copyWith(signingIn: true, lastError: '');
    try {
      await ref.read(tokengineBridgeProvider).login();
    } catch (error) {
      if (ref.mounted) {
        state = state.copyWith(signingIn: false, lastError: error.toString());
      }
    }
  }

  /// 退出登录：清掉原生会话并刷新，RootGate 会自动回到登录门。
  Future<void> signOut() async {
    await ref.read(tokengineBridgeProvider).logout();
    await _refresh();
  }

  void _onEvent(Map<Object?, Object?> event) {
    if (event['event'] != 'result') return;
    if (event['ok'] == true) {
      state = state.copyWith(signingIn: false, lastError: '');
      unawaited(_refresh());
      if (ref.read(localConnectionProvider).value != null) {
        unawaited(provisionTokengine(ref).catchError((Object _) {}));
      }
    } else {
      state = state.copyWith(signingIn: false, lastError: (event['message'] as String?) ?? '');
    }
  }
}

final tokengineProvider = NotifierProvider<TokengineController, TokengineState>(TokengineController.new);
