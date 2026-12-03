import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/tokengine_state.dart';
import '../../l10n/l10n.dart';
import '../../state/account_state.dart';
import '../account/account_widgets.dart';
import '../common/overview_card.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';

/// 账号页：只展示 Tokengine 授权登录的账户信息，不再提供 DeepSeek 登录或余额。
class TokengineAccountPage extends ConsumerWidget {
  const TokengineAccountPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tok = ref.watch(tokengineProvider);
    final name = tok.name.trim().isEmpty ? 'Tokengine' : tok.name.trim();
    final profile = AccountProfile(id: name, name: name, contact: name, avatarUrl: tok.avatarUrl);

    return AppPage.list(
      title: l10n.engineAccountTitle,
      children: [
        OverviewCard(
          leading: AccountAvatar(profile: profile, size: OverviewCard.avatarSize),
          title: Text(name),
          subtitle: Text(tok.loggedIn ? l10n.commonSignedIn : l10n.thinkBuddyLoginSubtitle),
          semanticLabel: l10n.hubSettingsAccountSemantics(
            name,
            tok.loggedIn ? l10n.commonSignedIn : l10n.thinkBuddyLoginSubtitle,
          ),
        ),
        SettingsSection(
          title: 'Tokengine',
          children: [
            SettingsTile(
              icon: Icons.person_outline,
              title: name,
              subtitle: tok.loggedIn ? l10n.commonSignedIn : l10n.thinkBuddyLoginAction,
            ),
            if (tok.endpoint.isNotEmpty) SettingsTile(icon: Icons.link, title: 'Tokengine', subtitle: tok.endpoint),
          ],
        ),
        Center(
          child: TextButton.icon(
            onPressed: tok.loggedIn ? () => unawaited(ref.read(tokengineProvider.notifier).signOut()) : null,
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            icon: const Icon(Icons.logout, size: 19),
            label: Text(l10n.commonSignOut),
          ),
        ),
      ],
    );
  }
}
