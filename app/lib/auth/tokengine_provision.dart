import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../state/connection_state.dart';
import '../state/provider_backend.dart';
import '../state/provider_keys.dart';
import '../state/settings_state.dart';
import 'tokengine_bridge.dart';

/// Tokengine 在本机 DSH 上的路由 id（providers_api 的 route 命名规则）。
const tokengineRoute = 'tokengine';

/// 把已登录的 Tokengine 会话注册成本机引擎的自定义 provider（OpenAI 兼容）。
///
/// 与 providers 页的手动创建走同一条路：`settings/mutate` 声明路由（密钥按
/// 引用命名），`credentials/set` 写入 ai_token，手机侧存一份自愈副本
/// （[SettingsController.saveProviderKey]，`customProviderIds` 随之为真）。
///
/// 幂等：路由已声明且手机侧已存副本时是空操作。运行时重置会清掉引擎侧的
/// 路由与凭据，下次引擎连接再次调用时按会话重建；凭据缺失由
/// [healProviderKeys] 在连接流程里补。失败向外抛，由调用方决定重试。
Future<void> provisionTokengine(Ref ref) async {
  final client = ref.read(localConnectionProvider).value?.client;
  if (client == null) return;
  final session = await ref.read(tokengineBridgeProvider).readSession();
  if (session == null) return;

  final backend = ClientProviderBackend(client, isLocal: true, hostLabel: appL10n.commonThisPhone);
  final settings = await backend.read();
  // 引擎没有挂 llm-pi-ai 适配器：无从注入，留给用户在 providers 页手动配。
  if (settings == null) return;

  if (settings.byRoute(tokengineRoute) == null) {
    final keyRef = deriveProviderKeyRef(tokengineRoute);
    await backend.create(
      ProviderProfile(
        route: tokengineRoute,
        displayName: 'Tokengine',
        api: ProviderApi.openaiCompletions.wire,
        baseUrl: session.baseUrl,
        apiKeyEnv: keyRef,
        models: [
          for (final model in session.models)
            ProviderModelSpec(id: model, contextWindow: session.contextWindows[model]),
        ],
      ),
    );
    await backend.storeKey(keyRef, session.apiKey);
  }
  if (!ref.read(settingsProvider).customProviderIds.contains(tokengineRoute)) {
    await ref.read(settingsProvider.notifier).saveProviderKey(tokengineRoute, session.apiKey);
  }
}
