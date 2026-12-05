import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/exercise.dart';
import '../../models/organization.dart';
import '../../models/routine.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/routine_provider.dart';
import '../technique_sheet.dart';
import '../workout/plate_calculator_sheet.dart';
import '../workout/warmup_calculator_sheet.dart';

/// Category grouping inside the Quick Command Palette.
enum CommandPaletteSection {
  navigation('Navegación & Herramientas Flagship'),
  b2b('Acciones Rápidas B2B'),
  tools('Herramientas instantáneas'),
  routines('Tus rutinas'),
  exercises('Ejercicios');

  final String title;
  const CommandPaletteSection(this.title);
}

/// Action descriptor rendered inside [CommandPaletteDialog].
class CommandPaletteItem {
  final String id;
  final String title;
  final String? subtitle;
  final IconData icon;
  final CommandPaletteSection section;
  final List<String> keywords;
  final Color? accentColor;
  final String? shortcutHint;
  final String? route;
  final bool pushRoute;
  final void Function(BuildContext context)? customAction;
  final Exercise? exercise;

  const CommandPaletteItem({
    required this.id,
    required this.title,
    required this.icon,
    required this.section,
    this.subtitle,
    this.keywords = const [],
    this.accentColor,
    this.shortcutHint,
    this.route,
    this.pushRoute = false,
    this.customAction,
    this.exercise,
  });
}

/// Strips Spanish/Latin diacritics and lowercases text for accent-insensitive fuzzy matching.
String normalizeCommandText(String raw) {
  final lower = raw.trim().toLowerCase();
  if (lower.isEmpty) return '';
  final buf = StringBuffer();
  for (var i = 0; i < lower.length; i++) {
    switch (lower[i]) {
      case 'á':
      case 'à':
      case 'ä':
      case 'â':
        buf.write('a');
      case 'é':
      case 'è':
      case 'ë':
      case 'ê':
        buf.write('e');
      case 'í':
      case 'ì':
      case 'ï':
      case 'î':
        buf.write('i');
      case 'ó':
      case 'ò':
      case 'ö':
      case 'ô':
        buf.write('o');
      case 'ú':
      case 'ù':
      case 'ü':
      case 'û':
        buf.write('u');
      case 'ñ':
        buf.write('n');
      default:
        buf.write(lower[i]);
    }
  }
  return buf.toString();
}

bool _isSubsequence(String needle, String haystack) {
  if (needle.isEmpty) return true;
  var ni = 0;
  for (var hi = 0; hi < haystack.length && ni < needle.length; hi++) {
    if (haystack.codeUnitAt(hi) == needle.codeUnitAt(ni)) {
      ni++;
    }
  }
  return ni == needle.length;
}

/// Computes a fuzzy match relevance score (`> 0` = match, `0` = no match).
int fuzzyCommandScore(String query, CommandPaletteItem item) {
  final normalizedQuery = normalizeCommandText(query);
  if (normalizedQuery.isEmpty) return 1;

  final tokens = normalizedQuery
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return 1;

  final title = normalizeCommandText(item.title);
  final subtitle = normalizeCommandText(item.subtitle ?? '');
  final route = normalizeCommandText(item.route ?? '');
  final keywords = item.keywords.map(normalizeCommandText).toList();

  var score = 0;
  for (final token in tokens) {
    if (title == token) {
      score += 140;
    } else if (title.startsWith(token)) {
      score += 105;
    } else if (title.contains(token)) {
      score += 75;
    } else if (keywords.any((k) => k.startsWith(token))) {
      score += 62;
    } else if (keywords.any((k) => k.contains(token)) ||
        subtitle.contains(token) ||
        route.contains(token)) {
      score += 45;
    } else if (token.length >= 2 && _isSubsequence(token, title)) {
      score += 26;
    } else if (token.length >= 3 && keywords.any((k) => _isSubsequence(token, k))) {
      score += 16;
    } else {
      return 0;
    }
  }
  return score;
}

bool _paletteOpening = false;
int _activePaletteDialogs = 0;

bool get _isPaletteActive => _paletteOpening || _activePaletteDialogs > 0;

/// Opens the Spotlight / Raycast / Linear-style Global Command Palette modal.
///
/// Optionally accepts [onNavigate] to intercept route dispatches (useful in
/// standalone tests or custom navigation wrappers).
Future<void> showCommandPalette(
  BuildContext context,
  WidgetRef ref, {
  void Function(String route, {bool push})? onNavigate,
  void Function(Exercise exercise)? onSelectExercise,
}) async {
  if (_isPaletteActive || !context.mounted) return;
  _paletteOpening = true;
  CommandPaletteItem? selected;
  try {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    selected = await showGeneralDialog<CommandPaletteItem>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar paleta de comandos',
      barrierColor: Colors.black.withValues(alpha: 0.72),
      transitionDuration:
          disableAnimations ? Duration.zero : const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, __) => const CommandPaletteDialog(),
      transitionBuilder: (dialogContext, anim, _, child) {
        if (disableAnimations) return child;
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  } finally {
    _paletteOpening = false;
  }

  if (selected == null || !context.mounted) return;

  if (selected.customAction != null) {
    selected.customAction!(context);
    return;
  }

  if (selected.id.startsWith('exercise:')) {
    Exercise? matched = selected.exercise;
    if (matched == null) {
      final id = int.tryParse(selected.id.substring('exercise:'.length));
      final exercises = ref.read(allExercisesProvider).valueOrNull ?? const [];
      for (final e in exercises) {
        if (e.id == id) {
          matched = e;
          break;
        }
      }
    }
    if (matched != null) {
      if (onSelectExercise != null) {
        onSelectExercise(matched);
      } else {
        unawaited(
          showTechniqueSheet(
            context,
            exerciseId: matched.id,
            name: matched.name,
            muscleGroup: matched.muscleGroup,
            category: matched.category,
            description: matched.description,
          ),
        );
      }
      return;
    }
  }

  final route = selected.route;
  if (route == null || route.isEmpty) return;

  if (onNavigate != null) {
    onNavigate(route, push: selected.pushRoute);
    return;
  }

  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  try {
    if (selected.pushRoute) {
      router.push(route);
    } else {
      router.go(route);
    }
  } catch (_) {
    // Gracefully ignore unregistered future wave routes if invoked before merge.
  }
}

/// Global keyboard shortcut wrapper binding `Ctrl+K` and `Cmd/Meta+K`
/// to open [showCommandPalette] across Desktop & Web without stealing focus
/// from descendant inputs or stopping after `FocusScope.unfocus()`.
class CommandPaletteShortcuts extends ConsumerStatefulWidget {
  final Widget child;
  final bool enabled;
  final void Function(String route, {bool push})? onNavigate;
  final void Function(Exercise exercise)? onSelectExercise;

  const CommandPaletteShortcuts({
    super.key,
    required this.child,
    this.enabled = true,
    this.onNavigate,
    this.onSelectExercise,
  });

  @override
  ConsumerState<CommandPaletteShortcuts> createState() =>
      _CommandPaletteShortcutsState();
}

class _CommandPaletteShortcutsState
    extends ConsumerState<CommandPaletteShortcuts> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    super.dispose();
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (!widget.enabled || !mounted || _isPaletteActive) return false;
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyK) return false;

    final keyboard = HardwareKeyboard.instance;
    if ((!keyboard.isControlPressed && !keyboard.isMetaPressed) ||
        keyboard.isAltPressed) {
      return false;
    }

    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    showCommandPalette(
      context,
      ref,
      onNavigate: widget.onNavigate,
      onSelectExercise: widget.onSelectExercise,
    );
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Spotlight / Linear-style obsidian command palette dialog.
class CommandPaletteDialog extends ConsumerStatefulWidget {
  const CommandPaletteDialog({super.key});

  @override
  ConsumerState<CommandPaletteDialog> createState() =>
      _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends ConsumerState<CommandPaletteDialog> {
  final TextEditingController _queryController = TextEditingController();
  late final FocusNode _searchFocusNode;
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};

  String _query = '';
  int _selectedIndex = 0;
  bool _dismissed = false;
  List<CommandPaletteItem> _lastFiltered = const [];

  @override
  void initState() {
    super.initState();
    _paletteOpening = false;
    _activePaletteDialogs++;
    _searchFocusNode = FocusNode(onKeyEvent: _onSearchKeyEvent);
  }

  KeyEventResult _onSearchKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveSelection(1, _lastFiltered.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveSelection(-1, _lastFiltered.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_lastFiltered.isNotEmpty) {
        final idx = _selectedIndex.clamp(0, _lastFiltered.length - 1);
        _submitItem(_lastFiltered[idx]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    if (_activePaletteDialogs > 0) {
      _activePaletteDialogs--;
    }
    _queryController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<CommandPaletteItem> _buildCatalog({
    required OrganizationSummary? activeOrg,
    required List<Routine> routines,
    required List<Exercise> exercises,
    required BrandTheme brand,
  }) {
    final items = <CommandPaletteItem>[
      // 1. Navegación & Herramientas Flagship
      CommandPaletteItem(
        id: 'nav:home',
        title: 'Inicio',
        subtitle: 'Panel principal, racha y objetivos',
        icon: Icons.home_rounded,
        section: CommandPaletteSection.navigation,
        route: '/',
        accentColor: brand.primary,
        keywords: const ['home', 'dashboard', 'inicio', 'resumen', 'panel'],
      ),
      CommandPaletteItem(
        id: 'nav:workout',
        title: 'Entrenar',
        subtitle: 'Sesión activa, series, peso y temporizador',
        icon: Icons.fitness_center_rounded,
        section: CommandPaletteSection.navigation,
        route: '/workout',
        accentColor: brand.primary,
        keywords: const ['workout', 'entrenar', 'sesion', 'gym', 'training', 'series'],
      ),
      CommandPaletteItem(
        id: 'nav:spotter',
        title: 'Spotter IA (Cámara + Voz)',
        subtitle: 'Análisis biomecánico en vivo, VBT y comandos por voz',
        icon: Icons.videocam_rounded,
        section: CommandPaletteSection.navigation,
        route: '/form-scanner',
        pushRoute: true,
        accentColor: brand.secondary,
        keywords: const [
          'spotter',
          'ia',
          'ai',
          'camara',
          'camera',
          'voz',
          'voice',
          'form',
          'scanner',
          'tecnica',
          'pose',
          'vbt',
        ],
      ),
      const CommandPaletteItem(
        id: 'nav:anatomy',
        title: 'Estudio Anatómico 3D',
        subtitle: 'Mapa muscular interactivo y fatiga por grupo',
        icon: Icons.accessibility_new_rounded,
        section: CommandPaletteSection.navigation,
        route: '/anatomy',
        accentColor: AppTheme.hot,
        keywords: [
          'estudio',
          'anatomico',
          'anatomy',
          '3d',
          'musculos',
          'muscles',
          'mapa',
          'corporal',
          'fatiga',
        ],
      ),
      CommandPaletteItem(
        id: 'nav:programs',
        title: 'Planificador de Mesociclos IA',
        subtitle: 'Periodización inteligente por bloques y progresión',
        icon: Icons.calendar_month_rounded,
        section: CommandPaletteSection.navigation,
        route: '/programs',
        accentColor: brand.primary,
        keywords: const [
          'planificador',
          'mesociclos',
          'ia',
          'programs',
          'programas',
          'periodizacion',
          'bloques',
          'planner',
        ],
      ),
      const CommandPaletteItem(
        id: 'nav:wellness',
        title: 'Bienestar & Nutrición',
        subtitle: 'Macros, hidratación, sueño y recuperación',
        icon: Icons.favorite_rounded,
        section: CommandPaletteSection.navigation,
        route: '/wellness',
        accentColor: AppTheme.success,
        keywords: [
          'bienestar',
          'nutricion',
          'wellness',
          'macros',
          'sueno',
          'sleep',
          'calorias',
          'agua',
          'recuperacion',
        ],
      ),
      CommandPaletteItem(
        id: 'nav:club',
        title: 'Clubs & B2B',
        subtitle: 'Tu gimnasio, pase QR, clases y comunidad',
        icon: Icons.apartment_rounded,
        section: CommandPaletteSection.navigation,
        route: '/club',
        accentColor: brand.primary,
        keywords: const ['clubs', 'club', 'b2b', 'gimnasio', 'gym', 'organizacion', 'pase', 'qr'],
      ),
      const CommandPaletteItem(
        id: 'nav:boss',
        title: 'Boss Fight',
        subtitle: 'Raid cooperativo semanal contra el jefe',
        icon: Icons.whatshot_rounded,
        section: CommandPaletteSection.navigation,
        route: '/boss',
        accentColor: AppTheme.fire,
        keywords: ['boss', 'fight', 'jefe', 'raid', 'batalla', 'cooperativo'],
      ),
      CommandPaletteItem(
        id: 'nav:card',
        title: 'Carta 3D',
        subtitle: 'Tu tarjeta holográfica de atleta compartible',
        icon: Icons.style_rounded,
        section: CommandPaletteSection.navigation,
        route: '/card',
        pushRoute: true,
        accentColor: brand.secondary,
        keywords: const ['carta', '3d', 'card', 'athlete', 'tarjeta', 'holografica'],
      ),
      CommandPaletteItem(
        id: 'nav:stats',
        title: 'Estadísticas',
        subtitle: 'Volumen semanal, PRs, 1RM y consistencia',
        icon: Icons.bar_chart_rounded,
        section: CommandPaletteSection.navigation,
        route: '/stats',
        accentColor: brand.secondary,
        keywords: const ['estadisticas', 'stats', 'analytics', 'volumen', 'progreso', '1rm', 'pr', 'heatmap'],
      ),
      const CommandPaletteItem(
        id: 'nav:ranking',
        title: 'Rankings',
        subtitle: 'Clasificación global y entre amigos',
        icon: Icons.military_tech_rounded,
        section: CommandPaletteSection.navigation,
        route: '/ranking',
        accentColor: AppTheme.warning,
        keywords: ['rankings', 'ranking', 'leaderboard', 'clasificacion', 'top'],
      ),
      const CommandPaletteItem(
        id: 'nav:league',
        title: 'Ligas',
        subtitle: 'División semanal, ascensos y recompensas',
        icon: Icons.emoji_events_rounded,
        section: CommandPaletteSection.navigation,
        route: '/league',
        accentColor: AppTheme.warning,
        keywords: ['ligas', 'league', 'division', 'temporada', 'ascenso'],
      ),
      CommandPaletteItem(
        id: 'nav:coach',
        title: 'Coach IA',
        subtitle: 'Asistente inteligente de entrenamiento y técnica',
        icon: Icons.auto_awesome_rounded,
        section: CommandPaletteSection.navigation,
        route: '/coach',
        pushRoute: true,
        accentColor: brand.primary,
        keywords: const ['coach', 'ia', 'ai', 'entrenador', 'asistente', 'consejo'],
      ),
      CommandPaletteItem(
        id: 'nav:routines',
        title: 'Rutinas',
        subtitle: 'Tus plantillas, divisiones y rutinas del coach',
        icon: Icons.list_alt_rounded,
        section: CommandPaletteSection.navigation,
        route: '/routines',
        accentColor: brand.primary,
        keywords: const ['rutinas', 'routines', 'plantillas', 'split', 'templates'],
      ),
      CommandPaletteItem(
        id: 'nav:exercises',
        title: 'Ejercicios',
        subtitle: 'Catálogo completo con técnica y músculos',
        icon: Icons.menu_book_rounded,
        section: CommandPaletteSection.navigation,
        route: '/exercises',
        accentColor: brand.secondary,
        keywords: const ['ejercicios', 'exercises', 'biblioteca', 'catalogo', 'tecnica'],
      ),
      const CommandPaletteItem(
        id: 'nav:friends',
        title: 'Amigos',
        subtitle: 'Conexiones, solicitudes y comparativas',
        icon: Icons.group_rounded,
        section: CommandPaletteSection.navigation,
        route: '/friends',
        accentColor: AppTheme.success,
        keywords: ['amigos', 'friends', 'social', 'comunidad', 'seguidores'],
      ),
      CommandPaletteItem(
        id: 'nav:chat',
        title: 'Mensajes',
        subtitle: 'Conversaciones directas con amigos y coaches',
        icon: Icons.chat_bubble_rounded,
        section: CommandPaletteSection.navigation,
        // Router maps the inbox view to /conversations (/chat/:userId requires a userId).
        route: '/conversations',
        accentColor: brand.secondary,
        keywords: const ['mensajes', 'chat', 'conversaciones', 'conversations', 'messages', 'dm', 'inbox'],
      ),
      CommandPaletteItem(
        id: 'nav:profile',
        title: 'Perfil',
        subtitle: 'Tu cuenta, insignias, metas y configuración',
        icon: Icons.person_rounded,
        section: CommandPaletteSection.navigation,
        route: '/profile',
        accentColor: brand.primary,
        keywords: const ['perfil', 'profile', 'cuenta', 'ajustes', 'settings', 'usuario'],
      ),

      // 2. Acciones Rápidas B2B (only when activeOrganization != null && operational staff).
      // Backend MembershipStatus.isStaffOperational() requires ACTIVE ONLY (TRIAL, PAUSED,
      // EXPIRED, PENDING, LEFT all fail with 403).
      if (activeOrg != null && activeOrg.isOperationalStaff) ...[
        CommandPaletteItem(
          id: 'b2b:dashboard',
          title: 'Abrir Panel B2B',
          subtitle: '${activeOrg.name} · CRM, retención y KPIs',
          icon: Icons.dashboard_customize_rounded,
          section: CommandPaletteSection.b2b,
          route: '/club/${activeOrg.id}/b2b',
          accentColor: brand.primary,
          keywords: ['b2b', 'panel', 'admin', 'dashboard', 'crm', 'socios', activeOrg.name],
        ),
        CommandPaletteItem(
          id: 'b2b:kiosk',
          title: 'Modo Kiosco QR',
          subtitle: 'Check-in rápido en recepción para ${activeOrg.name}',
          icon: Icons.qr_code_scanner_rounded,
          section: CommandPaletteSection.b2b,
          route: '/club/${activeOrg.id}/kiosk',
          pushRoute: true,
          accentColor: AppTheme.success,
          keywords: ['kiosco', 'kiosk', 'qr', 'recepcion', 'checkin', 'acceso', activeOrg.name],
        ),
        CommandPaletteItem(
          id: 'b2b:wallboard',
          title: 'Modo TV Wallboard',
          subtitle: 'Pantalla en vivo para gimnasio · ${activeOrg.name}',
          icon: Icons.tv_rounded,
          section: CommandPaletteSection.b2b,
          route: '/club/${activeOrg.id}/wallboard',
          pushRoute: true,
          accentColor: AppTheme.warning,
          keywords: ['tv', 'wallboard', 'pantalla', 'monitor', 'live', 'directo', activeOrg.name],
        ),
      ],

      // 3. Herramientas instantáneas
      CommandPaletteItem(
        id: 'tool:plates',
        title: 'Calculadora de Discos',
        subtitle: 'Calcula los discos olímpicos por lado al instante',
        icon: Icons.calculate_rounded,
        section: CommandPaletteSection.tools,
        accentColor: brand.secondary,
        shortcutHint: 'Herramienta',
        keywords: const [
          'calculadora',
          'discos',
          'plates',
          'barra',
          'barbell',
          'peso',
          'carga',
        ],
        customAction: (ctx) => showPlateCalculatorSheet(ctx, initialWeight: 60.0),
      ),
      CommandPaletteItem(
        id: 'tool:warmup',
        title: 'Generador de Calentamiento',
        subtitle: 'Pirámide progresiva científica redondeada a 2.5 kg',
        icon: Icons.local_fire_department_rounded,
        section: CommandPaletteSection.tools,
        accentColor: AppTheme.fire,
        shortcutHint: 'Herramienta',
        keywords: const [
          'generador',
          'calentamiento',
          'warmup',
          'warm',
          'piramide',
          'series',
          'aproximacion',
        ],
        customAction: (ctx) => showWarmupCalculatorSheet(ctx, initialWeightKg: 100.0),
      ),
    ];

    // 4. User routines (live-filtered from cached provider, zero extra calls)
    for (final routine in routines) {
      items.add(
        CommandPaletteItem(
          id: 'routine:${routine.id}',
          title: routine.name,
          subtitle:
              '${routine.exercises.length} ejercicios${routine.isCoachAssigned ? ' · Asignada por coach' : ''}',
          icon: Icons.playlist_play_rounded,
          section: CommandPaletteSection.routines,
          route: '/routines/${routine.id}',
          accentColor: brand.secondary,
          keywords: [
            'rutina',
            'routine',
            routine.name,
            if (routine.description != null) routine.description!,
          ],
        ),
      );
    }

    // 5. Exercises (live-filtered from cached provider, zero extra calls)
    for (final exercise in exercises) {
      final localizedMuscle = muscleName(exercise.muscleGroup);
      items.add(
        CommandPaletteItem(
          id: 'exercise:${exercise.id}',
          title: exercise.name,
          subtitle: localizedMuscle,
          icon: Icons.sports_gymnastics_rounded,
          section: CommandPaletteSection.exercises,
          route: '/exercises',
          accentColor: brand.primary,
          exercise: exercise,
          keywords: [
            'ejercicio',
            'exercise',
            exercise.name,
            exercise.muscleGroup,
            localizedMuscle,
            exercise.category,
          ],
        ),
      );
    }

    return items;
  }

  List<CommandPaletteItem> _filterItems(List<CommandPaletteItem> catalog) {
    final trimmed = _query.trim();
    if (trimmed.isEmpty) {
      // Keep default view snappy and uncluttered: all nav, B2B, tools, plus up to 4 routines & 4 exercises.
      final result = <CommandPaletteItem>[];
      var routineCount = 0;
      var exerciseCount = 0;
      for (final item in catalog) {
        if (item.section == CommandPaletteSection.routines) {
          if (routineCount >= 4) continue;
          routineCount++;
        } else if (item.section == CommandPaletteSection.exercises) {
          if (exerciseCount >= 4) continue;
          exerciseCount++;
        }
        result.add(item);
      }
      return result;
    }

    final scored = <(CommandPaletteItem item, int score, int order)>[];
    for (var i = 0; i < catalog.length; i++) {
      final s = fuzzyCommandScore(trimmed, catalog[i]);
      if (s > 0) {
        scored.add((catalog[i], s, i));
      }
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : a.$3.compareTo(b.$3);
    });
    return scored.take(28).map((e) => e.$1).toList();
  }

  void _moveSelection(int delta, int count) {
    if (count <= 0) return;
    final nextIndex = ((_selectedIndex + delta) % count + count) % count;
    setState(() {
      _selectedIndex = nextIndex;
    });
    _ensureSelectionVisible(nextIndex, delta, count);
  }

  void _ensureSelectionVisible(int index, int delta, int count) {
    if (index < 0 || index >= _lastFiltered.length) return;
    final itemId = _lastFiltered[index].id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _itemKeys[itemId]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignmentPolicy: delta >= 0
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          duration: Duration.zero,
        );
        return;
      }
      if (!_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final roughOffset = index == 0
          ? 0.0
          : (index >= count - 1
              ? maxExtent
              : (index / math.max(1, count - 1)) * maxExtent);
      _scrollController.jumpTo(roughOffset.clamp(0.0, maxExtent));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final materializedCtx = _itemKeys[itemId]?.currentContext;
        if (materializedCtx != null) {
          Scrollable.ensureVisible(
            materializedCtx,
            alignmentPolicy: delta >= 0
                ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
                : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
            duration: Duration.zero,
          );
        }
      });
    });
  }

  void _close() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    Navigator.of(context).pop();
  }

  void _submitItem(CommandPaletteItem item) {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    AppTheme.tap();
    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final activeOrg = ref.watch(activeOrganizationProvider);
    final routines = ref.watch(myRoutinesProvider).valueOrNull ?? const [];
    final exercises = ref.watch(allExercisesProvider).valueOrNull ?? const [];

    final catalog = _buildCatalog(
      activeOrg: activeOrg,
      routines: routines,
      exercises: exercises,
      brand: brand,
    );
    final filtered = _filterItems(catalog);
    _lastFiltered = filtered;
    final safeSelected =
        filtered.isEmpty ? 0 : _selectedIndex.clamp(0, filtered.length - 1);

    final size = MediaQuery.sizeOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isCompact = size.width < 460;
    final verticalPad = size.height < 480 ? 10.0 : 20.0;
    final availableHeight = math.max(
      140.0,
      size.height - viewInsets.bottom - viewPadding.top - viewPadding.bottom - verticalPad * 2,
    );
    final dialogMaxHeight = math.min(580.0, availableHeight * 0.92);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveSelection(1, filtered.length),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveSelection(-1, filtered.length),
        const SingleActivator(LogicalKeyboardKey.escape): _close,
        const SingleActivator(LogicalKeyboardKey.enter): () {
          if (filtered.isNotEmpty) {
            _submitItem(filtered[safeSelected]);
          }
        },
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () {
          if (filtered.isNotEmpty) {
            _submitItem(filtered[safeSelected]);
          }
        },
      },
      child: AnimatedPadding(
        duration:
            disableAnimations ? Duration.zero : const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 14 : 24,
                vertical: verticalPad,
              ),
              child: Material(
                color: Colors.transparent,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 600,
                    maxHeight: dialogMaxHeight,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(1.1),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          (Color.lerp(Colors.white, brand.primary, 0.35) ?? brand.primary)
                              .withValues(alpha: 0.42),
                          brand.primary.withValues(alpha: 0.32),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: brand.primary.withValues(alpha: 0.24),
                          blurRadius: 42,
                          spreadRadius: -6,
                          offset: const Offset(0, 14),
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.65),
                          blurRadius: 40,
                          offset: const Offset(0, 20),
                        ),
                      ],
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF1A1A2C), Color(0xFF11111D)],
                        ),
                        borderRadius: BorderRadius.circular(23),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Search header bar
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.search_rounded,
                                  color: brand.primary,
                                  size: 22,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    key: const Key('command_palette_search_input'),
                                    controller: _queryController,
                                    focusNode: _searchFocusNode,
                                    autofocus: true,
                                    cursorColor: brand.primary,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: AppTheme.textPrimary,
                                    ),
                                    decoration: const InputDecoration(
                                      hintText: 'Buscar pantallas, herramientas, rutinas...',
                                      hintStyle: TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 14.5,
                                      ),
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                                    ),
                                    textInputAction: TextInputAction.go,
                                    onChanged: (val) {
                                      setState(() {
                                        _query = val;
                                        _selectedIndex = 0;
                                      });
                                      if (_scrollController.hasClients) {
                                        _scrollController.jumpTo(0.0);
                                      }
                                    },
                                    onSubmitted: (_) {
                                      if (filtered.isNotEmpty) {
                                        _submitItem(filtered[safeSelected]);
                                      }
                                    },
                                  ),
                                ),
                                if (_query.isNotEmpty)
                                  IconButton(
                                    tooltip: 'Limpiar búsqueda',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: AppTheme.textSecondary,
                                    ),
                                    onPressed: () {
                                      _queryController.clear();
                                      setState(() {
                                        _query = '';
                                        _selectedIndex = 0;
                                      });
                                      if (_scrollController.hasClients) {
                                        _scrollController.jumpTo(0.0);
                                      }
                                      _searchFocusNode.requestFocus();
                                    },
                                  ),
                                Semantics(
                                  button: true,
                                  label: 'Cerrar paleta',
                                  child: Tooltip(
                                    message: 'Cerrar paleta',
                                    child: InkWell(
                                      onTap: _close,
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.surface,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: brand.primary.withValues(alpha: 0.26),
                                          ),
                                        ),
                                        child: const Text(
                                          'ESC',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textSecondary,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.08),
                          ),

                          // Results list
                          Flexible(
                            child: filtered.isEmpty
                                ? const SingleChildScrollView(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 24,
                                      vertical: 28,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.search_off_rounded,
                                          size: 36,
                                          color: AppTheme.textMuted,
                                        ),
                                        SizedBox(height: 10),
                                        Text(
                                          'Sin coincidencias',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                        SizedBox(height: 4),
                                        Text(
                                          'Prueba con «calentamiento», «discos», «spotter» o un ejercicio.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : _buildResultsList(
                                    items: filtered,
                                    selectedIndex: safeSelected,
                                    showSectionHeaders: _query.trim().isEmpty,
                                    brand: brand,
                                    disableAnimations: disableAnimations,
                                  ),
                          ),

                          // Footer keyboard hints
                          if (!isCompact && availableHeight >= 260) ...[
                            Divider(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.07),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              color: AppTheme.surface.withValues(alpha: 0.72),
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _KbdHint(keys: '↑↓', label: 'Navegar'),
                                            SizedBox(width: 14),
                                            _KbdHint(keys: '↵', label: 'Ejecutar'),
                                            SizedBox(width: 14),
                                            _KbdHint(keys: 'ESC', label: 'Cerrar'),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '${filtered.length} ${filtered.length == 1 ? 'resultado' : 'resultados'}',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultsList({
    required List<CommandPaletteItem> items,
    required int selectedIndex,
    required bool showSectionHeaders,
    required BrandTheme brand,
    required bool disableAnimations,
  }) {
    final activeIds = <String>{for (final item in items) item.id};
    _itemKeys.removeWhere((id, _) => !activeIds.contains(id));

    final rows = <Widget>[];
    CommandPaletteSection? currentSection;

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (showSectionHeaders && item.section != currentSection) {
        currentSection = item.section;
        rows.add(
          Padding(
            padding: EdgeInsets.fromLTRB(16, rows.isEmpty ? 10 : 14, 16, 6),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 10,
                  decoration: BoxDecoration(
                    gradient: brand.brandGradient,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    currentSection.title.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      final isSelected = i == selectedIndex;
      final accent = item.accentColor ?? brand.primary;
      final isBrandPrimary = accent == brand.primary;
      final itemGlobalKey = _itemKeys.putIfAbsent(item.id, GlobalKey.new);

      rows.add(
        Padding(
          key: itemGlobalKey,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: MouseRegion(
            onEnter: (_) {
              if (_selectedIndex != i) {
                setState(() => _selectedIndex = i);
              }
            },
            child: InkWell(
              key: Key('command_item_${item.id}'),
              onTap: () => _submitItem(item),
              borderRadius: BorderRadius.circular(14),
              child: AnimatedContainer(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 110),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? accent.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected
                        ? accent.withValues(alpha: 0.45)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 110),
                      width: 3,
                      height: isSelected ? 22 : 0,
                      decoration: BoxDecoration(
                        gradient: isBrandPrimary ? brand.brandGradient : null,
                        color: isBrandPrimary ? null : accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: isSelected && isBrandPrimary
                            ? brand.brandGradient
                            : null,
                        color: isSelected && isBrandPrimary
                            ? null
                            : accent.withValues(alpha: isSelected ? 0.24 : 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected && isBrandPrimary
                              ? Colors.white.withValues(alpha: 0.18)
                              : accent.withValues(alpha: isSelected ? 0.42 : 0.14),
                          width: 0.8,
                        ),
                      ),
                      child: Icon(
                        item.icon,
                        size: 18,
                        color: isSelected && isBrandPrimary
                            ? brand.onBrandGradient
                            : accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          if (item.subtitle != null &&
                              item.subtitle!.isNotEmpty) ...[
                            const SizedBox(height: 1),
                            Text(
                              item.subtitle!,
                              maxLines: 1,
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
                    if (item.shortcutHint != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? accent.withValues(alpha: 0.18)
                              : AppTheme.cardHigh,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: isSelected
                                ? accent.withValues(alpha: 0.45)
                                : Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Text(
                          item.shortcutHint!,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? AppTheme.textPrimary
                                : AppTheme.textSecondary,
                          ),
                        ),
                      )
                    else if (isSelected)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(
                          Icons.keyboard_return_rounded,
                          size: 14,
                          color: accent,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 10),
      shrinkWrap: true,
      children: rows,
    );
  }
}

class _KbdHint extends StatelessWidget {
  final String keys;
  final String label;

  const _KbdHint({required this.keys, required this.label});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: AppTheme.cardHigh,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: brand.primary.withValues(alpha: 0.24)),
          ),
          child: Text(
            keys,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: AppTheme.textSecondary,
          ),
        ),
      ],
    );
  }
}
