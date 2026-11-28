import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:xaneo/l10n/app_localizations.dart';

import '../../config/app_config.dart';
import '../../config/feature_flags.dart';
import '../../l10n/account_localizations.dart';
import '../../l10n/appearance_strings.dart';
import '../../l10n/xb_subscription_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locale_provider.dart';
import '../../services/api/api_client.dart';
import '../../styles/app_styles.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/mobile_accounts_modal.dart';
import '../../widgets/common/mobile_language_modal.dart';
import '../../widgets/common/mobile_settings_modals.dart';
import '../../widgets/common/mobile_xb_subscription_modal.dart';
import '../../widgets/common/mobile_xnx_theme_modal.dart';
import '../../widgets/xb_display_name.dart';
import '../../widgets/xb_personalization.dart';
import '../auth/login_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.showTitle = true, this.tablet = false});

  final bool showTitle;
  final bool tablet;

  void _openNameEmoji(BuildContext context) {
    final auth = context.read<AuthProvider>();
    showXbNameEmojiEditor(
      context,
      context.read<ApiClient>().dio,
      onSaved: (id, values) {
        if (auth.user?.id.toString() == id) {
          unawaited(auth.updateCurrentUser({'name_emojis': values}));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasUser = context.select((AuthProvider auth) => auth.user != null);
    final language = context.select(
      (LocaleProvider locale) => locale.currentLanguageName,
    );
    final strings = AppLocalizations.of(context)!;
    final appearance = AppearanceStrings.of(context);
    final xb = XbSubscriptionLocalizations.of(context);

    final account = _SettingsSection(
      title: strings.akkaunt_38ac,
      rows: [
        _SettingsRow(
          icon: Icons.group_outlined,
          title: AccountLocalizations.of(context).text('title'),
          onTap: () => MobileAccountsModal.show(context),
        ),
        _SettingsRow(
          icon: Icons.badge_outlined,
          title: strings.lichnyeDannye_be85,
          onTap: () => MobilePersonalModal.show(context),
        ),
        _SettingsRow(
          icon: Icons.lock_outline,
          title: strings.privatnost_0899,
          onTap: () => MobilePrivacyModal.show(context),
        ),
        _SettingsRow(
          icon: Icons.shield_outlined,
          title: strings.bezopasnost_3677,
          onTap: () => MobileSecurityModal.show(context),
        ),
        if (FeatureFlags.xbSubscriptionEnabled && hasUser) ...[
          _SettingsRow(
            icon: Icons.sentiment_satisfied_alt_outlined,
            title: xb.text(
              'messenger.premium.nameEmojiSettingsTitle',
            ),
            onTap: () => _openNameEmoji(context),
          ),
          _SettingsRow(
            icon: Icons.auto_awesome_outlined,
            title: xb.text(
              'messenger.premium.appearanceSettingsTitle',
            ),
            onTap: () => showXbAppearanceEditor(
              context,
              context.read<ApiClient>().dio,
            ),
          ),
        ],
        if (FeatureFlags.xbSubscriptionEnabled)
          _SettingsRow(
            icon: Icons.layers_outlined,
            title: xb.text('messenger.premium.menuTitle'),
            onTap: () => MobileXbSubscriptionModal.show(context),
          ),
      ],
    );
    final application = _SettingsSection(
      title: strings.prilozhenie_38aa,
      rows: [
        _SettingsRow(
          icon: Icons.palette_outlined,
          title: appearance.get('themeSection'),
          onTap: () => MobileXnxThemeModal.show(context),
        ),
        _SettingsRow(
          icon: Icons.chat_bubble_outline_rounded,
          title: appearance.get('chatSection'),
          onTap: () => MobileAppearanceModal.show(context),
        ),
        _SettingsRow(
          icon: Icons.notifications_none_rounded,
          title: strings.uvedomleniya_d2ed,
          onTap: () => MobileAppearanceModal.show(context),
        ),
        _SettingsRow(
          icon: Icons.language_rounded,
          title: strings.yazykInterfeysa_b78b,
          value: language,
          onTap: () => MobileLanguageModal.show(context),
        ),
      ],
    );
    final about = _SettingsSection(
      title: strings.oPrilozhenii_77b2,
      rows: [
        _SettingsRow(
          icon: Icons.info_outline_rounded,
          title: 'Xaneo Mobile',
          value: 'v${AppConfig.appVersion} (${AppConfig.buildNumber})',
          onTap: () => MobileAboutModal.show(context),
        ),
      ],
    );
    final session = _SettingsSection(
      title:
          AccountLocalizations.of(context).text('sessionSection').toUpperCase(),
      rows: [
        _SettingsRow(
          icon: Icons.logout_rounded,
          title: strings.vyytiIzAkkaunta_6d41,
          destructive: true,
          onTap: () async {
            await context.read<AuthProvider>().logout();
            if (!context.mounted) return;
            final navigator = Navigator.of(context);
            final login = MaterialPageRoute<void>(
              builder: (_) => const LoginScreen(),
            );
            if (tablet) {
              navigator.pushAndRemoveUntil(login, (_) => false);
            } else {
              navigator.pushReplacement(login);
            }
          },
        ),
      ],
    );

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = tablet && constraints.maxWidth >= 760;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: twoColumns ? 980 : 560),
              child: ListView(
                physics: const ClampingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  twoColumns ? 32 : 20,
                  tablet ? 24 : 14,
                  twoColumns ? 32 : 20,
                  showTitle ? 100 : 24,
                ),
                children: [
                  if (showTitle)
                    Semantics(
                      header: true,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            strings.settings,
                            style: AppStyles.mainScreenTitle.copyWith(
                              color: context.xaneoTextPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (hasUser) ...[
                    if (showTitle) const SizedBox(height: 18),
                    const _SettingsProfile(),
                  ],
                  const SizedBox(height: 22),
                  if (twoColumns)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                account,
                                const SizedBox(height: 20),
                                session,
                              ]),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                application,
                                const SizedBox(height: 20),
                                about,
                              ]),
                        ),
                      ],
                    )
                  else ...[
                    account,
                    const SizedBox(height: 20),
                    application,
                    const SizedBox(height: 20),
                    about,
                    const SizedBox(height: 20),
                    session,
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SettingsProfile extends StatelessWidget {
  const _SettingsProfile();

  @override
  Widget build(BuildContext context) {
    final profile = context.select((AuthProvider auth) {
      final user = auth.user;
      if (user == null) return null;
      return (
        id: user.id,
        name: user.firstName ?? user.username,
        username: user.username,
        avatar: user.avatar,
        gradient: user.avatarGradient,
        nameEmojis: user.nameEmojis,
      );
    });
    if (profile == null) return const SizedBox.shrink();

    final editLabel = AppLocalizations.of(context)!.redaktirovatProfil_56ad;
    return _SettingsPanel(
      child: InkWell(
        onTap: () => MobilePersonalModal.show(context),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 16, 12),
          child: Row(
            children: [
              AvatarWidget(
                avatar: profile.avatar,
                avatarGradient: profile.gradient,
                hasAvatar: profile.avatar?.isNotEmpty == true,
                username: profile.name,
                size: 48,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    XbDisplayName(
                      profile.name,
                      dio: context.read<ApiClient?>()?.dio,
                      person: {
                        'id': profile.id,
                        'name_emojis': profile.nameEmojis,
                      },
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: context.xaneoTextPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '@${profile.username}',
                      style: TextStyle(
                        fontSize: 13,
                        color: context.xaneoTextSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(width: 1, height: 32, color: context.xaneoDivider),
              const SizedBox(width: 14),
              Tooltip(
                message: editLabel,
                child: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: context.xaneoTextSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 2, bottom: 8),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.xaneoTextSecondary,
                ),
              ),
            ),
          ),
          _SettingsPanel(
            child: Column(
              children: [
                for (var index = 0; index < rows.length; index++) ...[
                  if (index != 0)
                    Divider(
                      color: context.xaneoDivider,
                      height: 1,
                      indent: _SettingsRow.textInset,
                      endIndent: 14,
                    ),
                  rows[index],
                ],
              ],
            ),
          ),
        ],
      );
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: context.xaneoSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.xaneoRadius(16)),
          side: BorderSide(color: context.xaneoDivider),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
    this.destructive = false,
  });

  static const double textInset = 48;

  final IconData icon;
  final String title;
  final String? value;
  final bool destructive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final errorColor = destructive ? Theme.of(context).colorScheme.error : null;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
          child: Row(
            children: [
              Icon(icon,
                  size: 20, color: errorColor ?? context.xaneoTextSecondary),
              const SizedBox(width: 14),
              Expanded(
                flex: 3,
                child: Text(
                  title,
                  style: TextStyle(
                    color: errorColor ?? context.xaneoTextPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (value case final label?) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: context.xaneoTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
              if (!destructive) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: context.xaneoTextMuted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
