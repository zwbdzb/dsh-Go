import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/tokengine_state.dart';
import '../../l10n/l10n.dart';
import '../../state/app_info.dart';
import '../shell/brand_mark.dart';
import '../theme/theme.dart';

/// 启动门：未登录 Tokengine 时 App 停在这里，登录成功后由 [RootGate]
/// 切到既有引导或首页。登录之前引擎不会被拉起（登录门在引擎之前）。
class TokengineLoginPage extends ConsumerWidget {
  const TokengineLoginPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tok = ref.watch(tokengineProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dshSystemOverlay(theme.brightness),
      child: AppBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandMark(size: 72, tile: true)),
                  const SizedBox(height: 16),
                  Text(
                    AppInfo.name,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.thinkBuddyLoginSubtitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 32),
                  if (tok.signingIn) ...[
                    const Center(child: CircularProgressIndicator()),
                    const SizedBox(height: 16),
                    Text(
                      l10n.thinkBuddyLoginBrowserHint,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ] else ...[
                    if (tok.lastError.isNotEmpty) ...[
                      Text(
                        l10n.thinkBuddyLoginFailed(tok.lastError),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                      ),
                      const SizedBox(height: 12),
                    ],
                    // No leading glyph here: BrandMark defaults to the theme's
                    // primary tint, which disappears on a filled primary button
                    // while still pushing the label right of centre.
                    //
                    // Centre the button itself, not just its label: the column
                    // stretches, so without this the blue box runs edge to edge
                    // and looks lopsided against the small mark above it.
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: tok.loaded
                                ? () => ref.read(tokengineProvider.notifier).signIn()
                                : null,
                            child: Text(l10n.thinkBuddyLoginAction),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
