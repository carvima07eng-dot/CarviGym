import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../config/tokens.dart';
import '../../models/ranking.dart';
import '../../models/stats.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/user_repository.dart';
import '../../services/local_server.dart';
import '../../services/report_exporter.dart';
import '../../services/screen_security_service.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/ui/ui.dart';
import 'athlete_card_screen.dart';

const goalLabels = {
  'HYPERTROPHY': 'Ganar músculo',
  'STRENGTH': 'Ganar fuerza',
  'FAT_LOSS': 'Perder grasa',
  'ENDURANCE': 'Resistencia',
  'GENERAL': 'Estar en forma',
};

const levelLabels = {
  'BEGINNER': 'Principiante',
  'INTERMEDIATE': 'Intermedio',
  'ADVANCED': 'Avanzado',
};

const _visibilityLabels = {
  'PUBLIC': 'Público',
  'FRIENDS_ONLY': 'Solo amigos',
  'PRIVATE': 'Privado',
};

const _dmLabels = {
  'EVERYONE': 'Todos',
  'FRIENDS_ONLY': 'Amigos y Club',
  'NONE': 'Nadie',
};

final _passwordLetterPattern = RegExp(r'\p{L}', unicode: true);
final _passwordDigitPattern = RegExp(r'\d');

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _exportingGdpr = false;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(myProfileProvider);
    final screenPrivacy = ref.watch(screenPrivacyModeProvider);
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      body: HeroAtmosphere(
        height: 360,
        child: profile.when(
          loading: () => const ResponsiveContainer(
            maxWidth: 960,
            child: _ProfileSkeleton(),
          ),
          error: (e, _) => ResponsiveContainer(
            maxWidth: 960,
            child: ErrorState(
              apiErrorMessage(e),
              onRetry: () => ref.invalidate(myProfileProvider),
            ),
          ),
          data: (user) {
            final bentoTiles = <_BentoExperience>[
              _BentoExperience(
                icon: Icons.view_in_ar_rounded,
                title: 'Estudio 3D',
                subtitle: 'Anatomía interactiva',
                route: '/anatomy',
                accent: brand.secondary,
              ),
              _BentoExperience(
                icon: Icons.calendar_month_rounded,
                title: 'Mesociclo IA',
                subtitle: 'Plan periodizado',
                route: '/programs',
                accent: brand.primary,
              ),
              _BentoExperience(
                icon: Icons.auto_awesome_rounded,
                title: 'Coach IA',
                subtitle: 'Asistente 24/7',
                route: '/coach',
                accent: const Color(0xFF9E7BFF),
              ),
              _BentoExperience(
                icon: Icons.business_center_rounded,
                title: 'CarviGym Clubs & Empresas B2B',
                subtitle: 'Pase QR y retos',
                route: '/club',
                accent: AppTheme.warning,
              ),
              _BentoExperience(
                icon: Icons.restaurant_rounded,
                title: 'Nutrición, Agua y Bienestar',
                subtitle: 'Macros y sueño',
                route: '/wellness',
                accent: AppTheme.success,
              ),
              _BentoExperience(
                icon: Icons.style_rounded,
                title: 'Mi Carta Holográfica 3D',
                subtitle: 'OVR y rangos',
                route: '/card',
                accent: brand.secondary,
              ),
              _BentoExperience(
                icon: Icons.videocam_rounded,
                title: 'Spotter IA por Cámara y Voz',
                subtitle: 'Técnica en vivo',
                route: '/form-scanner',
                accent: AppTheme.hot,
              ),
              _BentoExperience(
                icon: Icons.whatshot_rounded,
                title: 'Boss Fight Semanal',
                subtitle: 'Raid cooperativo',
                route: '/boss',
                accent: AppTheme.fire,
              ),
            ];

            final activityGroup = _SettingsGroupCard(
              title: 'Actividad',
              icon: Icons.bolt_rounded,
              rows: [
                _SettingsRowData(
                  icon: Icons.history_rounded,
                  title: 'Historial de entrenos',
                  onTap: () => context.push('/history'),
                ),
                _SettingsRowData(
                  icon: Icons.insights_rounded,
                  title: 'Estadísticas',
                  onTap: () => context.push('/stats'),
                ),
                _SettingsRowData(
                  icon: Icons.workspace_premium_rounded,
                  title: 'Logros e insignias',
                  onTap: () => context.push('/badges'),
                ),
                _SettingsRowData(
                  icon: Icons.flag_rounded,
                  title: 'Desafíos',
                  onTap: () => context.push('/challenges'),
                ),
                _SettingsRowData(
                  icon: Icons.list_alt_rounded,
                  title: 'Mis rutinas',
                  onTap: () => context.push('/routines'),
                ),
                _SettingsRowData(
                  icon: Icons.menu_book_rounded,
                  title: 'Ejercicios y progresión',
                  onTap: () => context.push('/exercises'),
                ),
              ],
            );

            final socialGroup = _SettingsGroupCard(
              title: 'Social',
              icon: Icons.people_alt_rounded,
              rows: [
                _SettingsRowData(
                  icon: Icons.people_alt_rounded,
                  title: 'Amigos',
                  onTap: () => context.push('/friends'),
                ),
                _SettingsRowData(
                  icon: Icons.chat_bubble_rounded,
                  title: 'Mensajes',
                  onTap: () => context.push('/conversations'),
                ),
              ],
            );

            final visLabel = _visibilityLabels[user.profileVisibility] ?? 'Público';
            final dmLabel = _dmLabels[user.allowDmsFrom] ?? 'Todos';
            final securityGroup = _SettingsGroupCard(
              key: const Key('profile_security_gdpr_group'),
              title: 'Seguridad y Privacidad (RGPD)',
              icon: Icons.shield_outlined,
              accentColor: brand.secondary,
              rows: [
                _SettingsRowData(
                  key: const Key('profile_change_password_row'),
                  icon: Icons.password_rounded,
                  title: 'Cambiar contraseña',
                  subtitle: 'Actualiza tu clave y protege tus sesiones',
                  onTap: () => _openChangePasswordSheet(context, ref),
                ),
                _SettingsRowData(
                  key: const Key('profile_logout_all_row'),
                  icon: Icons.devices_other_rounded,
                  title: 'Cerrar sesión en todos los dispositivos',
                  subtitle: 'Revoca tokens activos en móviles y PC',
                  onTap: () => _confirmLogoutAll(context, ref),
                ),
                _SettingsRowData(
                  key: const Key('profile_privacy_settings_row'),
                  icon: Icons.visibility_outlined,
                  title: 'Privacidad de perfil y mensajes',
                  subtitle: '$visLabel · Mensajes: $dmLabel',
                  onTap: () => _openPrivacySheet(context, ref, user),
                ),
                _SettingsRowData(
                  key: const Key('profile_flag_secure_row'),
                  icon: Icons.screenshot_monitor_rounded,
                  title: 'Modo privacidad de pantalla',
                  subtitle: 'Activa FLAG_SECURE contra capturas (Android)',
                  trailing: Switch.adaptive(
                    key: const Key('profile_flag_secure_switch'),
                    value: screenPrivacy,
                    onChanged: (v) {
                      AppTheme.tap();
                      ref.read(screenPrivacyModeProvider.notifier).setEnabled(v);
                    },
                  ),
                  onTap: () {
                    AppTheme.tap();
                    ref
                        .read(screenPrivacyModeProvider.notifier)
                        .setEnabled(!screenPrivacy);
                  },
                ),
                _SettingsRowData(
                  key: const Key('profile_gdpr_export_row'),
                  icon: Icons.download_for_offline_outlined,
                  title: 'Exportar mis datos RGPD (JSON)',
                  subtitle: _exportingGdpr
                      ? 'Generando archivo portable de tu cuenta...'
                      : 'Descarga una copia portátil de tu cuenta',
                  trailing: _exportingGdpr
                      ? AppSpinner(size: 18, strokeWidth: 2.2, color: brand.secondary)
                      : null,
                  onTap: () => _exportGdprData(context, ref, user),
                ),
                _SettingsRowData(
                  key: const Key('profile_delete_account_row'),
                  icon: Icons.delete_forever_rounded,
                  title: 'Eliminar mi cuenta permanentemente',
                  subtitle: 'Acción irreversible · requiere contraseña',
                  danger: true,
                  onTap: () => _openDeleteAccountSheet(context, ref),
                ),
              ],
            );

            final settingsGroup = _SettingsGroupCard(
              title: 'Ajustes',
              icon: Icons.tune_rounded,
              rows: [
                _SettingsRowData(
                  icon: Icons.edit_rounded,
                  title: 'Editar perfil',
                  onTap: () => context.push('/profile/edit'),
                ),
                _SettingsRowData(
                  icon: Icons.track_changes_rounded,
                  title: 'Cambiar objetivos',
                  onTap: () => context.push('/setup'),
                ),
                _SettingsRowData(
                  icon: Icons.school_rounded,
                  title: 'Ver tutorial',
                  onTap: () => context.push('/tutorial'),
                ),
                LocalServer.isSupported
                    ? _SettingsRowData(
                        icon: Icons.phone_android_rounded,
                        title: 'Conectar el móvil',
                        onTap: () => showServerSettingsDialog(context),
                      )
                    : _SettingsRowData(
                        icon: Icons.dns_rounded,
                        title: 'Servidor',
                        onTap: () => showServerSettingsDialog(context),
                      ),
                _SettingsRowData(
                  key: const Key('profile_logout_row'),
                  icon: Icons.logout_rounded,
                  title: 'Cerrar sesión',
                  danger: true,
                  onTap: () => _confirmLogout(context, ref),
                ),
              ],
            );

            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () async {
                await Future.wait([
                  ref.refresh(myProfileProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(myRanksProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(personalRecordsProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(progressProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(streakProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(badgesProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(leagueProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(myOrganizationsProvider.future).then<void>((_) {}, onError: (_) {}),
                ]);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                children: [
                  _ProfileHeader(user: user),
                  ResponsiveContainer(
                    maxWidth: 1020,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final isTwoCol = constraints.maxWidth >= 800;
                        final sections = <Widget>[
                          const _BestRankCard(),
                          const _Group('Experiencias CarviGym'),
                          _BentoGrid(
                            tiles: bentoTiles,
                            columns: constraints.maxWidth >= 700 ? 4 : 2,
                          ),
                          const SizedBox(height: 18),
                          if (isTwoCol)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      activityGroup,
                                      const SizedBox(height: 16),
                                      socialGroup,
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      securityGroup,
                                      const SizedBox(height: 16),
                                      settingsGroup,
                                    ],
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            activityGroup,
                            const SizedBox(height: 14),
                            socialGroup,
                            const SizedBox(height: 14),
                            securityGroup,
                            const SizedBox(height: 14),
                            settingsGroup,
                          ],
                        ];

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: disableAnimations
                              ? sections
                              : sections
                                  .animate(interval: 35.ms)
                                  .fadeIn(duration: 240.ms),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: '¿Cerrar sesión?',
      message:
          'Tendrás que iniciar sesión de nuevo en este dispositivo para acceder a tus entrenamientos, rangos y mensajes.',
      confirmLabel: 'Cerrar sesión',
      cancelLabel: 'Cancelar',
      icon: Icons.logout_rounded,
      destructive: true,
    );
    if (ok == true && context.mounted) {
      await ref.read(authStateProvider.notifier).logout();
    }
  }

  Future<void> _confirmLogoutAll(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: '¿Cerrar sesión en todos los dispositivos?',
      message:
          'Se revocarán inmediatamente todas tus sesiones activas en otros teléfonos, tablets y ordenadores.',
      confirmLabel: 'Cerrar todas',
      cancelLabel: 'Cancelar',
      icon: Icons.devices_other_rounded,
      destructive: true,
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(authStateProvider.notifier).logoutAll();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Todas las sesiones han sido cerradas correctamente.'),
        ),
      );
    } catch (e) {
      if (context.mounted) {
        messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
  }

  Future<void> _openChangePasswordSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final changed = await showObsidianSheet<bool>(
      context: context,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      builder: (_) => _ChangePasswordSheetContent(
        onSubmit: (currentPassword, newPassword) => ref
            .read(authStateProvider.notifier)
            .changePassword(currentPassword, newPassword),
      ),
    );
    if (changed == true) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Contraseña actualizada. Inicia sesión con tu nueva contraseña.',
          ),
        ),
      );
    }
  }

  Future<void> _openPrivacySheet(
    BuildContext context,
    WidgetRef ref,
    UserProfile user,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await showObsidianSheet<bool>(
      context: context,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      builder: (_) => _PrivacySettingsSheetContent(
        initialVisibility: user.profileVisibility,
        initialAllowDmsFrom: user.allowDmsFrom,
        onSave: (visibility, allowDms) async {
          await ref.read(userRepositoryProvider).updateProfile({
            'profileVisibility': visibility,
            'allowDmsFrom': allowDms,
          });
          ref.invalidate(myProfileProvider);
        },
      ),
    );
    if (saved == true && context.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Preferencias de privacidad actualizadas')),
      );
    }
  }

  Future<void> _exportGdprData(
    BuildContext context,
    WidgetRef ref,
    UserProfile user,
  ) async {
    if (_exportingGdpr) return;
    setState(() => _exportingGdpr = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final data = await ref.read(userRepositoryProvider).exportMyData();
      const encoder = JsonEncoder.withIndent('  ');
      final prettyJson = encoder.convert(data);
      final safeUser = user.username.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final result = await ReportExporter.saveAndOpenReport(
        filename: 'carvigym_datos_${safeUser.isEmpty ? 'usuario' : safeUser}.json',
        content: prettyJson,
        openInBrowser: false,
      );
      if (!context.mounted) return;
      if (result.savedPath != null && result.savedPath!.isNotEmpty) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Datos RGPD exportados en ${result.savedPath}'),
          ),
        );
      } else {
        await showObsidianSheet<void>(
          context: context,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
          builder: (sheetCtx) => _GdprExportPreviewSheet(jsonContent: prettyJson),
        );
      }
    } catch (e) {
      if (context.mounted) {
        messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    } finally {
      if (mounted) {
        setState(() => _exportingGdpr = false);
      }
    }
  }

  Future<void> _openDeleteAccountSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await showObsidianSheet<bool>(
      context: context,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      builder: (_) => _DeleteAccountSheetContent(
        onConfirmDelete: (password) async {
          await ref.read(userRepositoryProvider).deleteMyAccount(password);
          await ref.read(authStateProvider.notifier).clearSessionAfterDeletion();
        },
      ),
    );
    if (deleted == true) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Tu cuenta ha sido eliminada permanentemente.')),
      );
    }
  }
}

class _BentoExperience {
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  final Color accent;

  const _BentoExperience({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
    required this.accent,
  });
}

class _BentoGrid extends StatelessWidget {
  final List<_BentoExperience> tiles;
  final int columns;

  const _BentoGrid({
    required this.tiles,
    required this.columns,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += columns) {
      final chunk = tiles.sublist(
        i,
        (i + columns) > tiles.length ? tiles.length : (i + columns),
      );
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + columns < tiles.length ? 10 : 0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < columns; j++) ...[
                  if (j > 0) const SizedBox(width: 10),
                  if (j < chunk.length)
                    Expanded(child: _BentoTile(item: chunk[j]))
                  else
                    const Expanded(child: SizedBox.shrink()),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      key: const Key('profile_experiences_bento_grid'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _BentoTile extends StatelessWidget {
  final _BentoExperience item;

  const _BentoTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final tone = ensureDarkSurfaceLegibility(item.accent);
    return AppCard(
      variant: AppCardVariant.glass,
      radius: AppRadii.cardSm,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      borderColor: tone.withValues(alpha: 0.28),
      onTap: () => context.push(item.route),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      tone.withValues(alpha: 0.28),
                      tone.withValues(alpha: 0.08),
                    ],
                  ),
                  border: Border.all(color: tone.withValues(alpha: 0.45)),
                ),
                child: Icon(item.icon, size: 20, color: tone),
              ),
              const Spacer(),
              Icon(
                Icons.arrow_outward_rounded,
                size: 16,
                color: Colors.white.withValues(alpha: 0.38),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  height: 1.22,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingsRowData {
  final Key? key;
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool danger;

  const _SettingsRowData({
    this.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.trailing,
    this.danger = false,
  });
}

class _SettingsGroupCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color? accentColor;
  final List<_SettingsRowData> rows;

  const _SettingsGroupCard({
    super.key,
    required this.title,
    required this.icon,
    required this.rows,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final headerTone = ensureDarkSurfaceLegibility(accentColor ?? brand.primary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            children: [
              Icon(icon, size: 14, color: headerTone),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.overline.copyWith(color: AppTheme.textSecondary),
                ),
              ),
            ],
          ),
        ),
        AppCard(
          variant: AppCardVariant.standard,
          radius: AppRadii.card,
          margin: EdgeInsets.zero,
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.card),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 58,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  _SettingsGroupRow(row: rows[i], accent: headerTone),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SettingsGroupRow extends StatelessWidget {
  final _SettingsRowData row;
  final Color accent;

  const _SettingsGroupRow({
    required this.row,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final tone = row.danger ? AppTheme.error : accent;
    return Pressable(
      key: row.key,
      onTap: row.onTap,
      pressedScale: 0.99,
      borderRadius: BorderRadius.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: tone.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: tone.withValues(alpha: 0.28)),
              ),
              child: Icon(row.icon, size: 17, color: tone),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    row.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: row.danger ? AppTheme.error : AppTheme.textPrimary,
                    ),
                  ),
                  if (row.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      row.subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (row.trailing != null)
              row.trailing!
            else if (!row.danger)
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppTheme.textMutedAccessible,
              ),
          ],
        ),
      ),
    );
  }
}

class _ChangePasswordSheetContent extends ConsumerStatefulWidget {
  final Future<void> Function(String currentPassword, String newPassword) onSubmit;

  const _ChangePasswordSheetContent({required this.onSubmit});

  @override
  ConsumerState<_ChangePasswordSheetContent> createState() =>
      _ChangePasswordSheetContentState();
}

class _ChangePasswordSheetContentState
    extends ConsumerState<_ChangePasswordSheetContent> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _submitting = false;
  bool _disposed = false;
  Future<void> Function()? _releaseScreenSecurity;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _acquireScreenSecurity();
  }

  Future<void> _acquireScreenSecurity() async {
    final disposer = await ref.read(screenSecurityServiceProvider).acquire();
    if (_disposed) {
      await disposer();
    } else {
      _releaseScreenSecurity = disposer;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final release = _releaseScreenSecurity;
    _releaseScreenSecurity = null;
    if (release != null) {
      release();
    }
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await widget.onSubmit(_currentCtrl.text, _newCtrl.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorMessage = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return SingleChildScrollView(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconBadge(Icons.password_rounded, size: 40, gradient: brand.brandGradient),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Cambiar contraseña', style: AppText.sectionTitle),
                      Text(
                        'Cerrará sesiones activas en otros dispositivos',
                        style: AppText.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            TextFormField(
              key: const Key('change_pwd_current_field'),
              controller: _currentCtrl,
              obscureText: _obscureCurrent,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Contraseña actual',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  tooltip: _obscureCurrent ? 'Mostrar' : 'Ocultar',
                  icon: Icon(_obscureCurrent
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () =>
                      setState(() => _obscureCurrent = !_obscureCurrent),
                ),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Campo obligatorio' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('change_pwd_new_field'),
              controller: _newCtrl,
              obscureText: _obscureNew,
              maxLength: 72,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Nueva contraseña',
                helperText: 'Mín. 8 caracteres · al menos 1 letra y 1 número',
                helperMaxLines: 2,
                counterText: '',
                prefixIcon: const Icon(Icons.lock_reset_rounded),
                suffixIcon: IconButton(
                  tooltip: _obscureNew ? 'Mostrar' : 'Ocultar',
                  icon: Icon(_obscureNew
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscureNew = !_obscureNew),
                ),
              ),
              validator: (v) {
                final s = v ?? '';
                if (s.trim().isEmpty) return 'La nueva contraseña es obligatoria';
                if (s.length > 72 || utf8.encode(s).length > 72) {
                  return 'Máximo 72 caracteres';
                }
                if (s.length < 8) return 'Mínimo 8 caracteres';
                if (!_passwordLetterPattern.hasMatch(s) ||
                    !_passwordDigitPattern.hasMatch(s)) {
                  return 'Debe incluir al menos una letra y un número';
                }
                if (s == _currentCtrl.text) {
                  return 'Debe ser distinta de tu contraseña actual';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('change_pwd_confirm_field'),
              controller: _confirmCtrl,
              obscureText: _obscureConfirm,
              maxLength: 72,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Confirmar nueva contraseña',
                counterText: '',
                prefixIcon: const Icon(Icons.verified_user_outlined),
                suffixIcon: IconButton(
                  tooltip: _obscureConfirm ? 'Mostrar' : 'Ocultar',
                  icon: Icon(_obscureConfirm
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                ),
              ),
              validator: (v) =>
                  v != _newCtrl.text ? 'Las contraseñas no coinciden' : null,
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.error.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.error.withValues(alpha: 0.45)),
                ),
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(color: AppTheme.error, fontSize: 12.5),
                ),
              ),
            ],
            const SizedBox(height: 18),
            GradientButton(
              key: const Key('change_pwd_submit_button'),
              label: 'Actualizar contraseña',
              icon: Icons.check_rounded,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivacySettingsSheetContent extends StatefulWidget {
  final String initialVisibility;
  final String initialAllowDmsFrom;
  final Future<void> Function(String visibility, String allowDms) onSave;

  const _PrivacySettingsSheetContent({
    required this.initialVisibility,
    required this.initialAllowDmsFrom,
    required this.onSave,
  });

  @override
  State<_PrivacySettingsSheetContent> createState() =>
      _PrivacySettingsSheetContentState();
}

class _PrivacySettingsSheetContentState
    extends State<_PrivacySettingsSheetContent> {
  late String _visibility = _visibilityLabels.containsKey(widget.initialVisibility)
      ? widget.initialVisibility
      : 'PUBLIC';
  late String _allowDms = _dmLabels.containsKey(widget.initialAllowDmsFrom)
      ? widget.initialAllowDmsFrom
      : 'EVERYONE';
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_visibility, _allowDms);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(
                Icons.visibility_outlined,
                size: 40,
                gradient: brand.brandGradient,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Privacidad', style: AppText.sectionTitle),
                    Text(
                      'Controla quién ve tu perfil y quién puede escribirte',
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text('VISIBILIDAD DEL PERFIL', style: AppText.overline),
          const SizedBox(height: 8),
          for (final entry in _visibilityLabels.entries)
            _PrivacyChoiceTile(
              label: entry.value,
              subtitle: switch (entry.key) {
                'PUBLIC' => 'Cualquier atleta en CarviGym puede ver tus logros',
                'FRIENDS_ONLY' => 'Solo tus amigos aceptados ven tu perfil completo',
                _ => 'Tu perfil permanece oculto en búsquedas y rankings',
              },
              selected: _visibility == entry.key,
              onTap: () => setState(() => _visibility = entry.key),
            ),
          const SizedBox(height: 14),
          const Text('MENSAJES DIRECTOS', style: AppText.overline),
          const SizedBox(height: 8),
          for (final entry in _dmLabels.entries)
            _PrivacyChoiceTile(
              label: entry.value,
              subtitle: switch (entry.key) {
                'EVERYONE' => 'Cualquier usuario puede enviarte un mensaje',
                'FRIENDS_ONLY' => 'Solo tus amigos o miembros de tu club',
                _ => 'Nadie puede iniciar nuevas conversaciones contigo',
              },
              selected: _allowDms == entry.key,
              onTap: () => setState(() => _allowDms = entry.key),
            ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
          ],
          const SizedBox(height: 16),
          GradientButton(
            key: const Key('privacy_save_button'),
            label: 'Guardar privacidad',
            icon: Icons.shield_rounded,
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _PrivacyChoiceTile extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _PrivacyChoiceTile({
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? brand.primary.withValues(alpha: 0.16)
                : AppTheme.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? brand.primary : AppTheme.border,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? brand.primary : AppTheme.textMutedAccessible,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GdprExportPreviewSheet extends StatelessWidget {
  final String jsonContent;

  const _GdprExportPreviewSheet({required this.jsonContent});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconBadge(Icons.data_object_rounded, size: 40, gradient: brand.brandGradient),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Exportación RGPD (JSON)', style: AppText.sectionTitle),
                  Text(
                    'Vista previa segura · copia solo si deseas guardarlo',
                    style: AppText.caption,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Flexible(
          child: Container(
            constraints: const BoxConstraints(maxHeight: 280),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                jsonContent,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        GradientButton(
          label: 'Copiar JSON',
          icon: Icons.copy_rounded,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: jsonContent));
            if (context.mounted) {
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('JSON RGPD copiado al portapapeles')),
              );
            }
          },
        ),
      ],
    );
  }
}

class _DeleteAccountSheetContent extends ConsumerStatefulWidget {
  final Future<void> Function(String password) onConfirmDelete;

  const _DeleteAccountSheetContent({required this.onConfirmDelete});

  @override
  ConsumerState<_DeleteAccountSheetContent> createState() =>
      _DeleteAccountSheetContentState();
}

class _DeleteAccountSheetContentState
    extends ConsumerState<_DeleteAccountSheetContent> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  bool _deleting = false;
  bool _disposed = false;
  Future<void> Function()? _releaseScreenSecurity;
  String? _error;

  @override
  void initState() {
    super.initState();
    _acquireScreenSecurity();
  }

  Future<void> _acquireScreenSecurity() async {
    final disposer = await ref.read(screenSecurityServiceProvider).acquire();
    if (_disposed) {
      await disposer();
    } else {
      _releaseScreenSecurity = disposer;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final release = _releaseScreenSecurity;
    _releaseScreenSecurity = null;
    if (release != null) {
      release();
    }
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_deleting || !_formKey.currentState!.validate()) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await widget.onConfirmDelete(_passwordCtrl.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _deleting = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconBadge(
                  Icons.warning_amber_rounded,
                  size: 40,
                  gradient: LinearGradient(
                    colors: [Color(0xFFFF7A90), AppTheme.error],
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Eliminar cuenta permanentemente',
                        style: AppText.sectionTitle,
                      ),
                      Text(
                        'Se borrarán entrenos, rangos, mensajes y datos RGPD',
                        style: AppText.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.4)),
              ),
              child: const Text(
                'Esta acción no se puede deshacer. Introduce tu contraseña actual para confirmar la eliminación definitiva de tu cuenta.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textPrimary, height: 1.4),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('delete_account_password_field'),
              controller: _passwordCtrl,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Confirma tu contraseña',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Mostrar' : 'Ocultar',
                  icon: Icon(_obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Debes introducir tu contraseña'
                  : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
            ],
            const SizedBox(height: 16),
            GradientButton(
              key: const Key('delete_account_confirm_button'),
              label: 'Eliminar cuenta definitivamente',
              icon: Icons.delete_forever_rounded,
              loading: _deleting,
              gradient: const LinearGradient(
                colors: [Color(0xFFFF6B84), AppTheme.error],
              ),
              onPressed: _deleting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return Semantics(
      label: 'Cargando perfil',
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(20, topPad + 20, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: ShimmerBox.circle(size: 98)),
              const SizedBox(height: 14),
              const Center(child: ShimmerBox(width: 170, height: 26, radius: 8)),
              const SizedBox(height: 8),
              const Center(child: ShimmerBox(width: 110, height: 14, radius: 6)),
              const SizedBox(height: 12),
              const Center(child: ShimmerBox(width: 156, height: 32, radius: 18)),
              const SizedBox(height: 18),
              const Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        ShimmerBox(width: 48, height: 24, radius: 7),
                        SizedBox(height: 6),
                        ShimmerBox(width: 64, height: 10, radius: 5),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        ShimmerBox(width: 48, height: 24, radius: 7),
                        SizedBox(height: 6),
                        ShimmerBox(width: 64, height: 10, radius: 5),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        ShimmerBox(width: 48, height: 24, radius: 7),
                        SizedBox(height: 6),
                        ShimmerBox(width: 64, height: 10, radius: 5),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const ShimmerBox(height: 84, radius: 22),
              const SizedBox(height: 16),
              for (var i = 0; i < 4; i++) ...[
                const ShimmerBox(height: 52, radius: 18),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  const _Group(this.title);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 10, left: 4),
        child: Text(title.toUpperCase(), style: AppText.overline),
      );
}

class _ProfileHeader extends ConsumerWidget {
  final UserProfile user;
  const _ProfileHeader({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final activeOrg = ref.watch(activeOrganizationProvider);
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const <UserRank>[];
    final prs =
        ref.watch(personalRecordsProvider).valueOrNull ?? const <PersonalRecord>[];
    final progress = ref.watch(progressProvider).valueOrNull;
    final streak = ref.watch(streakProvider).valueOrNull;
    final recovery = ref.watch(recoveryProvider).valueOrNull;
    final ratings = AthleteRatings.compute(
      user: user,
      ranks: ranks,
      prs: prs,
      progress: progress,
      streak: streak,
      recovery: recovery,
    );
    final clubName =
        activeOrg?.name ?? (brand.isWhiteLabeled ? brand.clubName : null);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final avatarRing = Container(
      padding: const EdgeInsets.all(3),
      decoration:
          BoxDecoration(shape: BoxShape.circle, gradient: brand.brandGradient),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppTheme.background,
        ),
        child: AvatarWidget(
          imageUrl: user.profileImageUrl,
          name: user.name,
          radius: 46,
        ),
      ),
    );

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 16,
        20,
        20,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(AppTheme.background, brand.primary, 0.30) ??
                const Color(0xFF2A1F6B),
            Colors.transparent,
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: ResponsiveContainer(
        maxWidth: 960,
        child: Column(
          children: [
            if (disableAnimations)
              avatarRing
            else
              avatarRing
                  .animate()
                  .scale(duration: 500.ms, curve: Curves.easeOutBack),
            const SizedBox(height: 12),
            Text(
              user.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.display(32),
            ),
            Text(
              '@${user.username}',
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            if (clubName != null && clubName.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Pressable(
                onTap: () => context.push('/club'),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: brand.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                    border:
                        Border.all(color: brand.primary.withValues(alpha: 0.65)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.apartment_rounded,
                          size: 14, color: brand.primary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          clubName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: brand.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Pressable(
              onTap: () => context.push('/card'),
              borderRadius: BorderRadius.circular(22),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  gradient: brand.brandGradient,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: brand.primary.withValues(alpha: 0.42),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 15,
                      color: brand.onBrandGradient,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Carta 3D · OVR ${ratings.ovr}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: brand.onBrandGradient,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: brand.onBrandGradient,
                    ),
                  ],
                ),
              ),
            ),
            if (user.bio != null && user.bio!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                user.bio!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textSecondary),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (goalLabels.containsKey(user.fitnessGoal))
                  _chip(brand, Icons.flag_rounded, goalLabels[user.fitnessGoal]!),
                if (levelLabels.containsKey(user.experienceLevel))
                  _chip(
                    brand,
                    Icons.trending_up_rounded,
                    levelLabels[user.experienceLevel]!,
                  ),
                _chip(
                  brand,
                  Icons.calendar_month_rounded,
                  '${user.weeklyGoal} días/semana',
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                _stat('Entrenos', user.totalWorkouts),
                _stat('Seguidores', user.followersCount),
                _stat('Siguiendo', user.followingCount),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(BrandTheme brand, IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppTheme.card.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: brand.secondary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      );

  Widget _stat(String label, int value) => Expanded(
        child: Column(
          children: [
            AnimatedCount(value.toDouble(), style: AppTheme.display(30)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                style: AppTheme.label.copyWith(fontSize: 11),
              ),
            ),
          ],
        ),
      );
}

class _BestRankCard extends ConsumerWidget {
  const _BestRankCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const [];
    final streak = ref.watch(streakProvider).valueOrNull;
    if (ranks.isEmpty) return const SizedBox.shrink();
    final best = ranks.reduce((a, b) => a.rankPoints >= b.rankPoints ? a : b);
    final info = RankInfo.of(best.currentRank);
    return AppCard(
      glow: info.style.glow,
      onTap: () => context.go('/ranking'),
      child: Row(
        children: [
          RankEmblem(best.currentRank, size: 58),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('MEJOR RANGO', style: AppTheme.label),
                Text(
                  info.label,
                  style: AppTheme.display(28, color: info.style.main),
                ),
                Text(
                  muscleName(best.muscleGroup),
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (streak != null)
            Column(
              children: [
                const GradientIcon(
                  Icons.local_fire_department_rounded,
                  size: 28,
                  gradient: AppTheme.fireGradient,
                ),
                Text('${streak.longestStreak}', style: AppTheme.display(22)),
                Text(
                  'MEJOR RACHA',
                  style: AppTheme.label.copyWith(fontSize: 11),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
