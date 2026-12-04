import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/connection_state.dart';
import '../state/sessions_state.dart';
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
  /// One provisioning run at a time: login completion and a late engine
  /// connection can both ask for it.
  bool _provisioning = false;

  /// A trigger that arrived while a run was in flight.
  ///
  /// The first run can start before the engine's mux is ready and fail; if the
  /// trigger that would have succeeded is dropped here, the default model is
  /// never written and nothing tries again until the next login or reconnect.
  bool _provisionAgain = false;

  @override
  TokengineState build() {
    final subscription = ref.read(tokengineBridgeProvider).events().listen(_onEvent);
    ref.onDispose(subscription.cancel);
    // 本机引擎连上后（首启引导、之后每次启动）把 Tokengine 注入成 provider。
    ref.listen(localConnectionProvider, (_, next) {
      if (next.value != null) _provision();
    });
    unawaited(_refresh());
    return const TokengineState();
  }

  /// Tokengine 已登录且本机引擎在：注入 provider 与会话默认模型。
  ///
  /// 一次只跑一个。运行中再来的触发记下来，结束后补跑一次：第一次可能在
  /// 引擎 mux 就绪前开始而失败，丢掉那个触发会让默认模型永远写不进去。
  /// 补跑只认新的触发，失败不会自己循环重试。
  void _provision() {
    if (!state.loggedIn) return;
    if (ref.read(localConnectionProvider).value?.client == null) return;
    if (_provisioning) {
      _provisionAgain = true;
      return;
    }
    _provisioning = true;
    unawaited(
      provisionTokengine(ref).catchError((Object _) {}).whenComplete(() {
        _provisioning = false;
        if (!ref.mounted || !_provisionAgain) return;
        _provisionAgain = false;
        _provision();
      }),
    );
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
      if (account.loggedIn) _provision();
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
      // 登录完成回到新对话：App 上次关掉时开着的那个对话是登录前的会话，模型
      // 不是刚拿到的这个（[CurrentSessionController._restore] 在冷启动时就已经
      // 把它打开）。留在这里的话，第一条消息会被那个旧会话的模型接管，用户只能
      // 自己新开一个才用得上默认模型。旧对话仍在列表里，只是不再自动打开。
      ref.read(currentSessionProvider.notifier).select(null);
      // 读回登录态后由 [_refresh] 触发注入，和冷启动走同一条路。
      unawaited(_refresh());
    } else {
      state = state.copyWith(signingIn: false, lastError: (event['message'] as String?) ?? '');
    }
  }
}

final tokengineProvider = NotifierProvider<TokengineController, TokengineState>(TokengineController.new);
