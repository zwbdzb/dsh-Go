import 'dart:async';

import 'package:dsh_app/auth/tokengine_bridge.dart';
import 'package:dsh_app/auth/tokengine_state.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/auth/tokengine_login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

class _FakeBridge implements TokengineBridge {
  _FakeBridge({this.loggedIn = false});

  bool loggedIn;
  int startCalls = 0;
  final _events = StreamController<Map<Object?, Object?>>.broadcast();

  @override
  Stream<Map<Object?, Object?>> events() => _events.stream;

  @override
  Future<TokengineAccount> status() async => TokengineAccount(
    loggedIn: loggedIn,
    name: loggedIn ? 'Tokengine' : '',
    endpoint: loggedIn ? 'https://relay.example/v1' : '',
    modelCount: loggedIn ? 2 : 0,
  );

  @override
  Future<void> login() async {
    startCalls++;
    loggedIn = true;
    _events.add({'event': 'result', 'ok': true, 'message': 'https://relay.example/v1', 'models': 2});
  }

  @override
  Future<void> logout() async {
    loggedIn = false;
  }

  @override
  Future<TokengineSession?> readSession() async => null;
}

Widget _app(Widget home, List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    locale: AppLocale.zhCN,
    supportedLocales: AppLocale.supported,
    localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
    home: home,
  ),
);

void main() {
  test('未登录的会话读回为未登录', () async {
    final fake = _FakeBridge();
    final account = await fake.status();
    expect(account.loggedIn, isFalse);
  });

  test('已登录的会话读回为已登录', () async {
    final fake = _FakeBridge(loggedIn: true);
    final account = await fake.status();
    expect(account.loggedIn, isTrue);
  });

  testWidgets('登录门在未登录时展示登录按钮，点按发起一次登录', (tester) async {
    final fake = _FakeBridge();
    await tester.pumpWidget(_app(const TokengineLoginPage(), [tokengineBridgeProvider.overrideWithValue(fake)]));
    await tester.pump();

    expect(find.text('使用 Tokengine 登录'), findsOneWidget);
    expect(fake.startCalls, 0);

    await tester.tap(find.text('使用 Tokengine 登录'));
    await tester.pump();
    await tester.pump();

    expect(fake.startCalls, 1);
  });

  testWidgets('登录结果事件把状态推进为已登录', (tester) async {
    final fake = _FakeBridge();
    final container = ProviderContainer(overrides: [tokengineBridgeProvider.overrideWithValue(fake)]);
    addTearDown(container.dispose);

    await container.pump();
    expect(container.read(tokengineProvider).loaded, isTrue);
    expect(container.read(tokengineProvider).loggedIn, isFalse);

    await container.read(tokengineProvider.notifier).signIn();
    await container.pump();

    expect(fake.startCalls, 1);
    expect(container.read(tokengineProvider).loggedIn, isTrue);
    expect(container.read(tokengineProvider).signingIn, isFalse);
    expect(container.read(tokengineProvider).modelCount, 2);
  });
}
