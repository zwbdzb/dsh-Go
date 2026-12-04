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

/// 会话模型名单里对应 [tokengineDefaultModel] 的 id。
///
/// 中继的模型名由服务端配置，大小写、空格和连字符可能和常量不同（`Ai/` 前缀
/// 也可能没有）；先在名单里找常量本身，再按归一化（只留字母数字）找同一个
/// 名字。都没有时取名单里第一个 DeepSeek 模型，仍没有就取第一个模型，保证
/// 登录后新对话指向一个中继确实提供的模型，而不是一个叫不存在的名字。
String tokengineDefaultModelFrom(List<String> models) {
  if (models.isEmpty) throw ArgumentError.value(models, 'models', 'the login session lists no model');
  String normalize(String name) => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (models.contains(tokengineDefaultModel)) return tokengineDefaultModel;
  final wanted = normalize(tokengineDefaultModel);
  for (final model in models) {
    if (normalize(model) == wanted) return model;
  }
  for (final model in models) {
    if (normalize(model).contains('deepseekv41flash')) return model;
  }
  for (final model in models) {
    if (model.toLowerCase().contains('deepseek')) return model;
  }
  return models.first;
}

/// 把已登录的 Tokengine 会话注册成本机引擎的自定义 provider（OpenAI 兼容）。
///
/// 与 providers 页的手动创建走同一条路：`settings/mutate` 声明路由（密钥按
/// 引用命名），`credentials/set` 写入 ai_token，手机侧存一份自愈副本
/// （[SettingsController.saveProviderKey]，`customProviderIds` 随之为真）。
///
/// 幂等：路由已声明且手机侧已存副本时是空操作。默认模型在「当前主机就是
/// 本机、且还没指向中继的模型」时写入；写入放在自愈副本之前，存储失败不会
/// 拖住默认模型。运行时重置会清掉引擎侧的路由与凭据，下次引擎连接再次调用
/// 时按会话重建；凭据缺失由 [healProviderKeys] 在连接流程里补。失败向外抛，
/// 由调用方决定重试。
Future<void> provisionTokengine(Ref ref) async {
  final client = ref.read(localConnectionProvider).value?.client;
  if (client == null) return;
  // The host publishes the connection before its mux is ready; settings read
  // straight away can race the Host's own startup writes. Bounded like the
  // connection's own wait: a handshake that never lands must fail here rather
  // than hold the only provisioning slot for the rest of the session.
  await client.mux.ready(timeout: const Duration(seconds: 20));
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
  final model = tokengineDefaultModelFrom(session.models);
  await ensureTokengineDefaultModel(ref, model: model);
  if (!ref.read(settingsProvider).customProviderIds.contains(tokengineRoute)) {
    await ref.read(settingsProvider.notifier).saveProviderKey(tokengineRoute, session.apiKey);
  }
}

/// 登录后把新对话的默认模型设为中继的 [model]。
///
/// 只在本机引擎上做：自定义 provider 注册在本机，远程主机没有这条路由，
/// 把它的默认模型改成 tokengine 会指向一个不存在的模型。
///
/// 刚连上的引擎可能正在换一版设置（HostReady 让设置快照重建），这时写入
/// 会被安静地拒绝；因此看 [EngineSettingsController.write] 的结果，重建后
/// 再试一次。真写不进去（只读、被 home patch 覆盖）第二次会停在
/// [canEditDefaultModel]。
Future<void> ensureTokengineDefaultModel(Ref ref, {required String model}) async {
  final local = ref.read(localConnectionProvider).value?.client;
  final active = ref.read(activeConnectionProvider).value?.client;
  if (local == null || active == null || !identical(local, active)) return;

  for (var attempt = 0; attempt < 2; attempt++) {
    final settings = await ref.read(engineSettingsProvider.future);
    if (settings == null || !canEditDefaultModel(settings)) return;
    final current = defaultModelSelection(settings);
    if (current != null && current.provider == tokengineRoute && current.model == model) return;

    final written = await ref
        .read(engineSettingsProvider.notifier)
        .write(
          defaultModelSettingsNs,
          defaultModelOps(ModelSelection(provider: tokengineRoute, model: model)),
          fields: defaultModelSelectionFields,
        );
    if (written) return;
  }
}
