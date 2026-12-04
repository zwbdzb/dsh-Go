import 'dart:async';

import 'package:dsh_app/auth/tokengine_bridge.dart';
import 'package:dsh_app/auth/tokengine_provision.dart';
import 'package:dsh_app/auth/tokengine_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/models_state.dart';
import 'package:dsh_app/state/provider_keys.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../engine_settings/support.dart';
import '../shell/golden_harness.dart' show FakeSettings;

class _Local extends LocalConnectionController {
  _Local(this.client);
  final DshClient client;

  @override
  Future<HostConnection?> build() async => HostConnection(client: client, label: 'local', isLocal: true);
}

class _LateLocal extends LocalConnectionController {
  _LateLocal(this.client, this.ready);
  final DshClient client;
  final Completer<void> ready;

  @override
  Future<HostConnection?> build() async {
    await ready.future;
    return HostConnection(client: client, label: 'local', isLocal: true);
  }
}

class _Bridge implements TokengineBridge {
  _Bridge(this.session);
  final TokengineSession session;

  @override
  Stream<Map<Object?, Object?>> events() => const Stream.empty();

  @override
  Future<TokengineAccount> status() async => const TokengineAccount(loggedIn: true);

  @override
  Future<void> login() async {}

  @override
  Future<void> logout() async {}

  @override
  Future<TokengineSession?> readSession() async => session;
}

class _Vault implements ProviderKeyVault {
  final keys = <String, String>{};

  @override
  Future<Map<String, String>> readAll() async => {...keys};

  @override
  Future<void> write(String id, String key) async => keys[id] = key;

  @override
  Future<void> delete(String id) async => keys.remove(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('login provisioning points the engine default at the Tokengine model', () async {
    final host = FakeSettingsHost();
    final client = DshClient.withCarrier(host);
    addTearDown(client.close);
    final connection = HostConnection(client: client, label: '本机', isLocal: true);
    final session = TokengineSession(
      apiKey: 'synthetic',
      baseUrl: 'https://relay.example/v1',
      models: const [tokengineDefaultModel, 'Other'],
      contextWindows: const {},
    );
    final container = ProviderContainer(
      overrides: [
        localConnectionProvider.overrideWith(() => _Local(client)),
        activeConnectionProvider.overrideWithValue(AsyncData(connection)),
        settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        readListIdentityProvider.overrideWithValue(null),
        providerKeyVaultProvider.overrideWithValue(_Vault()),
        tokengineBridgeProvider.overrideWithValue(_Bridge(session)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(localConnectionProvider.future);
    final run = FutureProvider((ref) => provisionTokengine(ref));
    await container.read(run.future);

    final defaults = host.namespaces['agent-default-model']!.value;
    expect(defaults['provider'], tokengineRoute);
    expect(defaults['model'], tokengineDefaultModel);
  });

  test('a local engine arriving after login is provisioned', () async {
    final host = FakeSettingsHost();
    final client = DshClient.withCarrier(host);
    addTearDown(client.close);
    final ready = Completer<void>();
    final session = TokengineSession(
      apiKey: 'synthetic',
      baseUrl: 'https://relay.example/v1',
      models: const [tokengineDefaultModel, 'Other'],
      contextWindows: const {},
    );
    final container = ProviderContainer(
      overrides: [
        localConnectionProvider.overrideWith(() => _LateLocal(client, ready)),
        activeConnectionProvider.overrideWith((ref) => ref.watch(localConnectionProvider)),
        settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        readListIdentityProvider.overrideWithValue(null),
        providerKeyVaultProvider.overrideWithValue(_Vault()),
        tokengineBridgeProvider.overrideWithValue(_Bridge(session)),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(tokengineProvider, (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(tokengineProvider).loggedIn, isTrue);
    ready.complete();
    await container.read(localConnectionProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final defaults = host.namespaces['agent-default-model']!.value;
    expect(defaults['provider'], tokengineRoute);
    expect(defaults['model'], tokengineDefaultModel);
  });

  test('the default follows the relay listing when its spelling differs', () async {
    const listed = 'ai/DeepSeek-V4.1-Flash-1017';
    final host = FakeSettingsHost();
    final client = DshClient.withCarrier(host);
    addTearDown(client.close);
    final connection = HostConnection(client: client, label: '本机', isLocal: true);
    final session = TokengineSession(
      apiKey: 'synthetic',
      baseUrl: 'https://relay.example/v1',
      models: const [listed, 'Other'],
      contextWindows: const {},
    );
    final container = ProviderContainer(
      overrides: [
        localConnectionProvider.overrideWith(() => _Local(client)),
        activeConnectionProvider.overrideWithValue(AsyncData(connection)),
        settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        readListIdentityProvider.overrideWithValue(null),
        providerKeyVaultProvider.overrideWithValue(_Vault()),
        tokengineBridgeProvider.overrideWithValue(_Bridge(session)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(localConnectionProvider.future);
    final run = FutureProvider((ref) => provisionTokengine(ref));
    await container.read(run.future);

    expect(host.namespaces['agent-default-model']!.value['model'], listed);
  });

  test('provisioning again keeps a correct default without a second write', () async {
    final host = FakeSettingsHost();
    final client = DshClient.withCarrier(host);
    addTearDown(client.close);
    final connection = HostConnection(client: client, label: '本机', isLocal: true);
    final session = TokengineSession(
      apiKey: 'synthetic',
      baseUrl: 'https://relay.example/v1',
      models: const [tokengineDefaultModel],
      contextWindows: const {},
    );
    final container = ProviderContainer(
      overrides: [
        localConnectionProvider.overrideWith(() => _Local(client)),
        activeConnectionProvider.overrideWithValue(AsyncData(connection)),
        settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        readListIdentityProvider.overrideWithValue(null),
        providerKeyVaultProvider.overrideWithValue(_Vault()),
        tokengineBridgeProvider.overrideWithValue(_Bridge(session)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(localConnectionProvider.future);
    final run = FutureProvider((ref) => provisionTokengine(ref));
    await container.read(run.future);
    container.invalidate(run);
    await container.read(run.future);

    expect(host.mutates().where((call) => call['ns'] == defaultModelSettingsNs), hasLength(1));
  });

  test('model resolution falls back from the exact id to the listed spelling', () {
    expect(tokengineDefaultModelFrom(const [tokengineDefaultModel, 'Other']), tokengineDefaultModel);
    expect(tokengineDefaultModelFrom(const ['ai/deepseek-v4.1-flash-1017']), 'ai/deepseek-v4.1-flash-1017');
    expect(tokengineDefaultModelFrom(const ['DeepSeek V5', 'Other']), 'DeepSeek V5');
    expect(tokengineDefaultModelFrom(const ['Other']), 'Other');
  });
}
