import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../state/connection_state.dart';
import '../state/engine_settings_state.dart';
import '../state/model_defaults_state.dart';
import '../state/models_state.dart';
import '../state/provider_backend.dart';
import '../state/provider_keys.dart';
import '../state/settings_state.dart';
import 'tokengine_bridge.dart';

/// Tokengine 在本机 DSH 上的路由 id（providers_api 的 route 命名规则）。
const tokengineRoute = 'tokengine';

/// 登录 Tokengine 后默认选用的模型 id（中继 /v1/models 返回的 id）。
const tokengineDefaultModel = 'Ai/DeepSeek V4.1 Flash 1017';

/// 把已登录的 Tokengine 会话注册成本机引擎的自定义 provider（OpenAI 兼容）。
///
/// 与 providers 页的手动创建走同一条路：`settings/mutate` 声明路由（密钥按
/// 引用命名），`credentials/set` 写入 ai_token，手机侧存一份自愈副本
/// （[SettingsController.saveProviderKey]，`customProviderIds` 随之为真）。
///
/// 幂等：路由已声明且手机侧已存副本时是空操作。默认模型在「当前主机就是
/// 本机、且还没指向 [tokengineDefaultModel]」时写入，已经配好或被用户改成
/// 别的模型都不再动。运行时重置会清掉引擎侧的路由与凭据，下次引擎连接再次
/// 调用时按会话重建；凭据缺失由 [healProviderKeys] 在连接流程里补。失败向外
/// 抛，由调用方决定重试。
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
  await ensureTokengineDefaultModel(ref);
}

/// 登录后把新对话的默认模型设为 [tokengineDefaultModel]。
///
/// 只在本机引擎上做：自定义 provider 注册在本机，远程主机没有这条路由，
/// 把它的默认模型改成 tokengine 会指向一个不存在的模型。已经配好就跳过，
/// 用户之后手动改的默认模型也不再被这次幂等调用覆盖。
Future<void> ensureTokengineDefaultModel(Ref ref) async {
  final local = ref.read(localConnectionProvider).value?.client;
  final active = ref.read(activeConnectionProvider).value?.client;
  if (local == null || active == null || !identical(local, active)) return;

  final settings = await ref.read(engineSettingsProvider.future);
  if (settings == null || !canEditDefaultModel(settings)) return;
  final current = defaultModelSelection(settings);
  if (current != null &&
      current.provider == tokengineRoute &&
      current.model == tokengineDefaultModel) {
    return;
  }

  await ref.read(engineSettingsProvider.notifier).write(
    defaultModelSettingsNs,
    defaultModelOps(const ModelSelection(provider: tokengineRoute, model: tokengineDefaultModel)),
    fields: defaultModelSelectionFields,
  );
}
