part of 'b2b_dashboard_screen.dart';

class _CreateClassSheet extends ConsumerStatefulWidget {
  final int orgId;
  const _CreateClassSheet({required this.orgId});

  @override
  ConsumerState<_CreateClassSheet> createState() => _CreateClassSheetState();
}

class _CreateClassSheetState extends ConsumerState<_CreateClassSheet> {
  final _titleCtrl = TextEditingController();
  final _coachCtrl = TextEditingController(text: 'Coach Club');
  final _roomCtrl = TextEditingController(text: 'Sala Functional');
  final _capCtrl = TextEditingController(text: '18');
  final _durationCtrl = TextEditingController(text: '50');
  final _timeOfDayCtrl = TextEditingController(text: '18:00');

  bool _isRecurring = false;
  String _category = 'STRENGTH';
  DateTime _startTime = DateTime.now().add(const Duration(hours: 3));
  late DateTime _recurringStartDate;
  final Set<int> _selectedWeekdays = {1, 3, 5}; // L, X, V
  int _weeks = 4;

  bool _submitting = false;
  String? _titleError;
  String? _coachError;
  String? _roomError;
  String? _capError;
  String? _durationError;
  String? _weekdaysError;
  String? _timeError;
  String? _submitError;

  static const _categories = ['STRENGTH', 'HIIT', 'MOBILITY', 'SPINNING', 'YOGA', 'WELLNESS'];
  static const _weekdays = [
    (1, 'L'),
    (2, 'M'),
    (3, 'X'),
    (4, 'J'),
    (5, 'V'),
    (6, 'S'),
    (7, 'D'),
  ];
  static const _weekOptions = [2, 4, 6, 8];
  static final RegExp _timeRegex = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _recurringStartDate = _addCalendarDays(DateTime(now.year, now.month, now.day), 1);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _coachCtrl.dispose();
    _roomCtrl.dispose();
    _capCtrl.dispose();
    _durationCtrl.dispose();
    _timeOfDayCtrl.dispose();
    super.dispose();
  }

  ({int hour, int minute})? _parseTimeOfDay(String raw) {
    final trimmed = raw.trim();
    if (!_timeRegex.hasMatch(trimmed)) return null;
    final parts = trimmed.split(':');
    return (hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  List<DateTime> _computePlannedSlots(
    DateTime startDate,
    int weeks,
    Set<int> weekdays,
    int hour,
    int minute,
  ) =>
      computeRecurringClassSlots(
        startDate: startDate,
        weeks: weeks,
        weekdays: weekdays,
        hour: hour,
        minute: minute,
      );

  DateTime _nextMonday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final delta = (DateTime.monday - today.weekday + 7) % 7;
    return _addCalendarDays(today, delta == 0 ? 7 : delta);
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _startTime.isBefore(now) ? now : _startTime,
      firstDate: now,
      lastDate: _addCalendarDays(DateTime(now.year, now.month, now.day), 180),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startTime),
    );
    if (time == null || !mounted) return;
    setState(() {
      _startTime = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _pickRecurringStartDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      initialDate: _recurringStartDate.isBefore(today) ? today : _recurringStartDate,
      firstDate: today,
      lastDate: _addCalendarDays(today, 180),
    );
    if (date == null || !mounted) return;
    setState(() {
      _recurringStartDate = DateTime(date.year, date.month, date.day);
      _submitError = null;
    });
  }

  Future<void> _pickRecurringTime() async {
    final parsed = _parseTimeOfDay(_timeOfDayCtrl.text);
    final initial = parsed != null
        ? TimeOfDay(hour: parsed.hour, minute: parsed.minute)
        : const TimeOfDay(hour: 18, minute: 0);
    final time = await showTimePicker(context: context, initialTime: initial);
    if (time == null || !mounted) return;
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    setState(() {
      _timeOfDayCtrl.text = '$hh:$mm';
      _timeError = null;
      _submitError = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final title = _titleCtrl.text.trim();
    final coach = _coachCtrl.text.trim();
    final room = _roomCtrl.text.trim();
    final cap = int.tryParse(_capCtrl.text.trim());
    final duration = int.tryParse(_durationCtrl.text.trim());

    final titleErr = title.length < 2
        ? 'Introduce un título de al menos 2 caracteres'
        : (title.length > 120 ? 'Máximo 120 caracteres' : null);
    final coachErr = coach.isEmpty
        ? 'Indica el nombre del entrenador'
        : (coach.length > 80 ? 'Máximo 80 caracteres' : null);
    final roomErr = room.length > 60 ? 'Máximo 60 caracteres' : null;
    final capErr = (cap == null || cap < 1 || cap > 300) ? 'Entre 1 y 300' : null;
    final durErr = (duration == null || duration < 15 || duration > 180) ? 'Entre 15 y 180 min' : null;

    if (!_isRecurring) {
      final isPast = _startTime.isBefore(DateTime.now().subtract(const Duration(minutes: 5)));
      setState(() {
        _titleError = titleErr;
        _coachError = coachErr;
        _roomError = roomErr;
        _capError = capErr;
        _durationError = durErr;
        _weekdaysError = null;
        _timeError = null;
        _submitError = isPast ? 'La hora de inicio debe ser futura' : null;
      });
      if (titleErr != null ||
          coachErr != null ||
          roomErr != null ||
          capErr != null ||
          durErr != null ||
          _submitError != null) {
        return;
      }

      setState(() => _submitting = true);
      try {
        await ref.read(organizationRepositoryProvider).createClass(
              widget.orgId,
              title: title,
              category: _category,
              coachName: coach,
              room: room,
              startTime: _startTime,
              durationMinutes: duration!,
              capacity: cap!,
            );
        if (!mounted) return;
        Navigator.of(context).pop((isRecurring: false, title: title, count: 1));
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _submitError = apiErrorMessage(e);
          _submitting = false;
        });
      }
      return;
    }

    // Recurring schedule validation
    final parsedTime = _parseTimeOfDay(_timeOfDayCtrl.text);
    final daysErr = _selectedWeekdays.isEmpty ? 'Selecciona al menos un día de la semana' : null;
    final timeErr = parsedTime == null ? 'Usa formato HH:mm (ej. 18:30)' : null;
    String? submitErr;

    if (daysErr == null && timeErr == null && parsedTime != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final slots = _computePlannedSlots(
        _recurringStartDate,
        _weeks,
        _selectedWeekdays,
        parsedTime.hour,
        parsedTime.minute,
      );
      if (_recurringStartDate.isBefore(today)) {
        submitErr = 'La fecha de inicio debe ser hoy o futura';
      } else if (slots.isEmpty) {
        submitErr = 'No se generan sesiones con los días elegidos';
      } else if (slots.any((s) => !s.isAfter(now))) {
        submitErr = 'Todas las sesiones recurrentes deben programarse en el futuro';
      } else if (slots.length > 40) {
        submitErr = 'Máximo 40 sesiones por lote (reduce días o semanas)';
      }
    }

    setState(() {
      _titleError = titleErr;
      _coachError = coachErr;
      _roomError = roomErr;
      _capError = capErr;
      _durationError = durErr;
      _weekdaysError = daysErr;
      _timeError = timeErr;
      _submitError = submitErr;
    });
    if (titleErr != null ||
        coachErr != null ||
        roomErr != null ||
        capErr != null ||
        durErr != null ||
        daysErr != null ||
        timeErr != null ||
        submitErr != null) {
      return;
    }

    setState(() => _submitting = true);
    try {
      final sortedDays = _selectedWeekdays.toList()..sort();
      final created = await ref.read(organizationRepositoryProvider).createRecurringClasses(
            widget.orgId,
            title: title,
            category: _category,
            coachName: coach,
            room: room,
            capacity: cap!,
            durationMinutes: duration!,
            startDate: DateFormat('yyyy-MM-dd').format(_recurringStartDate),
            startTimeOfDay: _timeOfDayCtrl.text.trim(),
            daysOfWeek: sortedDays,
            weeks: _weeks,
          );
      if (!mounted) return;
      Navigator.of(context).pop((isRecurring: true, title: title, count: created.length));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  Widget _buildModeToggle(BrandTheme brand) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: _ModeSegmentButton(
                label: 'Clase única',
                selected: !_isRecurring,
                brand: brand,
                onTap: () => setState(() {
                  _isRecurring = false;
                  _weekdaysError = null;
                  _timeError = null;
                  _submitError = null;
                }),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 3,
              child: _ModeSegmentButton(
                label: 'Serie recurrente (2–8 sem.)',
                selected: _isRecurring,
                brand: brand,
                onTap: () => setState(() {
                  _isRecurring = true;
                  _submitError = null;
                }),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final parsedTime = _parseTimeOfDay(_timeOfDayCtrl.text);
    final plannedSlots = (_isRecurring && parsedTime != null)
        ? _computePlannedSlots(
            _recurringStartDate,
            _weeks,
            _selectedWeekdays,
            parsedTime.hour,
            parsedTime.minute,
          )
        : const <DateTime>[];
    final plannedCount = plannedSlots.length;
    final exceedsBatchCap = plannedCount > 40;
    final hasPastSlot = plannedSlots.isNotEmpty && plannedSlots.any((s) => !s.isAfter(DateTime.now()));

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Programar clase dirigida',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              _buildModeToggle(brand),
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                onChanged: (_) {
                  if (_titleError != null) setState(() => _titleError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Título',
                  hintText: 'Ej: HIIT Metabólico 45\'',
                  errorText: _titleError,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _categories
                    .map(
                      (c) => ChoiceChip(
                        label: Text(SpanishLabels.classCategoryLabel(c)),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _coachCtrl,
                      onChanged: (_) {
                        if (_coachError != null) setState(() => _coachError = null);
                      },
                      decoration: InputDecoration(labelText: 'Entrenador', errorText: _coachError),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _roomCtrl,
                      onChanged: (_) {
                        if (_roomError != null) setState(() => _roomError = null);
                      },
                      decoration: InputDecoration(labelText: 'Sala', errorText: _roomError),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _capCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (_capError != null) setState(() => _capError = null);
                      },
                      decoration: InputDecoration(labelText: 'Plazas', errorText: _capError),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _durationCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (_durationError != null) setState(() => _durationError = null);
                      },
                      decoration: InputDecoration(labelText: 'Duración (min)', errorText: _durationError),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (!_isRecurring) ...[
                OutlinedButton.icon(
                  onPressed: _pickDateTime,
                  icon: const Icon(Icons.calendar_month_rounded, size: 18),
                  label: Text(
                    'Inicio: ${DateFormat('EEE d MMM · HH:mm', 'es').format(_startTime)} (Cambiar)',
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in const [(1, 'En 1h'), (3, 'En 3h'), (24, 'Mañana'), (48, 'En 2 días')])
                      ActionChip(
                        label: Text(p.$2),
                        onPressed: () => setState(
                          () => _startTime = DateTime.now().add(Duration(hours: p.$1)),
                        ),
                      ),
                  ],
                ),
              ] else ...[
                const Text('Días de la semana', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final d in _weekdays)
                      FilterChip(
                        label: Text(d.$2),
                        selected: _selectedWeekdays.contains(d.$1),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _selectedWeekdays.add(d.$1);
                          } else {
                            _selectedWeekdays.remove(d.$1);
                          }
                          _weekdaysError = null;
                          _submitError = null;
                        }),
                      ),
                  ],
                ),
                if (_weekdaysError != null) ...[
                  const SizedBox(height: 4),
                  Text(_weekdaysError!, style: const TextStyle(color: AppTheme.error, fontSize: 12)),
                ],
                const SizedBox(height: 10),
                const Text('Duración de la serie', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final w in _weekOptions)
                      ChoiceChip(
                        label: Text('$w sem.'),
                        selected: _weeks == w,
                        onSelected: (_) => setState(() {
                          _weeks = w;
                          _submitError = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _pickRecurringStartDate,
                  icon: const Icon(Icons.calendar_today_rounded, size: 17),
                  label: Text('Inicio serie: ${DateFormat('dd/MM/yyyy').format(_recurringStartDate)} (Cambiar)'),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Mañana'),
                      onPressed: () {
                        final now = DateTime.now();
                        setState(() {
                          _recurringStartDate =
                              _addCalendarDays(DateTime(now.year, now.month, now.day), 1);
                          _submitError = null;
                        });
                      },
                    ),
                    ActionChip(
                      label: const Text('Próx. lunes'),
                      onPressed: () => setState(() {
                        _recurringStartDate = _nextMonday();
                        _submitError = null;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _timeOfDayCtrl,
                  keyboardType: TextInputType.datetime,
                  onChanged: (_) => setState(() {
                    _timeError = null;
                    _submitError = null;
                  }),
                  decoration: InputDecoration(
                    labelText: 'Hora de inicio (HH:mm)',
                    hintText: '18:00',
                    errorText: _timeError,
                    suffixIcon: IconButton(
                      tooltip: 'Elegir hora',
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      onPressed: _pickRecurringTime,
                    ),
                  ),
                ),
                if (plannedCount > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: (exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.primary)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.primary)
                            .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          exceedsBatchCap || hasPastSlot
                              ? Icons.warning_amber_rounded
                              : Icons.repeat_rounded,
                          size: 16,
                          color: exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.secondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            exceedsBatchCap
                                ? 'Se generarían $plannedCount sesiones (máximo 40 por lote)'
                                : hasPastSlot
                                    ? 'Alguna sesión de hoy ya ha pasado — ajusta la hora o inicia mañana'
                                    : 'Se generarán $plannedCount clases · $_weeks semanas · ${_timeOfDayCtrl.text.trim()}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              if (_submitError != null) ...[
                const SizedBox(height: 8),
                Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              GradientButton(
                label: _isRecurring ? 'Programar serie recurrente' : 'Publicar clase',
                icon: _isRecurring ? Icons.repeat_rounded : Icons.event_available_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
  }
}

class _ModeSegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final BrandTheme brand;
  final VoidCallback onTap;

  const _ModeSegmentButton({
    required this.label,
    required this.selected,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? brand.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? brand.onPrimary : AppTheme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _ClassAttendanceRosterSheet extends ConsumerStatefulWidget {
  final int orgId;
  final GymClassItem gymClass;
  final BrandTheme brand;

  const _ClassAttendanceRosterSheet({
    required this.orgId,
    required this.gymClass,
    required this.brand,
  });

  @override
  ConsumerState<_ClassAttendanceRosterSheet> createState() => _ClassAttendanceRosterSheetState();
}

class _ClassAttendanceRosterSheetState extends ConsumerState<_ClassAttendanceRosterSheet> {
  final Map<int, ({String status, int seq})> _userOverrides = {};
  final Set<int> _pendingUsers = {};
  int _mutationSeq = 0;
  int _refreshRequestedAtSeq = 0;
  bool _pendingRefresh = false;
  bool _dirtySinceRefresh = false;
  String? _actionError;

  ClassRosterKey get _rosterKey => (widget.orgId, widget.gymClass.id);

  void _reload() {
    setState(() {
      _userOverrides.removeWhere((uid, _) => !_pendingUsers.contains(uid));
      _pendingRefresh = false;
      _dirtySinceRefresh = false;
      _actionError = null;
    });
    ref.invalidate(classRosterProvider(_rosterKey));
  }

  ClassRoster _applyOverrides(ClassRoster fetched) {
    if (_userOverrides.isEmpty) return fetched;
    final mergedAttendees = fetched.attendees.map((a) {
      final override = _userOverrides[a.userId];
      if (override == null || override.status == a.status) return a;
      return ClassAttendee(
        userId: a.userId,
        displayName: a.displayName,
        username: a.username,
        profileImageUrl: a.profileImageUrl,
        status: override.status,
        membershipStatus: a.membershipStatus,
        bookedAt: a.bookedAt,
        attendanceMarkedAt: DateTime.now(),
      );
    }).toList();

    var confirmed = 0;
    var waitlist = 0;
    var attendedCnt = 0;
    var noShowCnt = 0;
    for (final a in mergedAttendees) {
      switch (a.status) {
        case 'CONFIRMED':
          confirmed++;
        case 'WAITLISTED':
          waitlist++;
        case 'ATTENDED':
          attendedCnt++;
        case 'NO_SHOW':
          noShowCnt++;
      }
    }
    return ClassRoster(
      classInfo: fetched.classInfo,
      confirmedCount: confirmed,
      waitlistCount: waitlist,
      attendedCount: attendedCnt,
      noShowCount: noShowCnt,
      attendees: mergedAttendees,
    );
  }

  Future<void> _markAttendance(ClassAttendee attendee, bool attended) async {
    if (_pendingUsers.contains(attendee.userId)) return;
    if ((attended && attendee.isAttended) || (!attended && attendee.isNoShow)) return;

    final seq = ++_mutationSeq;
    final prevOverride = _userOverrides[attendee.userId];
    final nextStatus = attended ? 'ATTENDED' : 'NO_SHOW';
    setState(() {
      _pendingUsers.add(attendee.userId);
      _actionError = null;
      _userOverrides[attendee.userId] = (status: nextStatus, seq: seq);
    });

    try {
      final updated = await ref.read(organizationRepositoryProvider).markClassAttendance(
            widget.orgId,
            widget.gymClass.id,
            userId: attendee.userId,
            attended: attended,
          );
      if (!mounted) return;
      AppTheme.tap();
      String serverStatus = nextStatus;
      for (final a in updated.attendees) {
        if (a.userId == attendee.userId) {
          serverStatus = a.status;
          break;
        }
      }
      var shouldRefresh = false;
      setState(() {
        _pendingUsers.remove(attendee.userId);
        if (_userOverrides[attendee.userId]?.seq == seq) {
          _userOverrides[attendee.userId] = (status: serverStatus, seq: seq);
        }
        _dirtySinceRefresh = true;
        if (_pendingUsers.isEmpty) {
          _refreshRequestedAtSeq = _mutationSeq;
          _pendingRefresh = true;
          _dirtySinceRefresh = false;
          shouldRefresh = true;
        }
      });
      if (shouldRefresh) {
        ref.invalidate(classRosterProvider(_rosterKey));
        ref.invalidate(organizationDetailProvider(widget.orgId));
      }
    } catch (e) {
      if (!mounted) return;
      var shouldRefresh = false;
      setState(() {
        _pendingUsers.remove(attendee.userId);
        if (_userOverrides[attendee.userId]?.seq == seq) {
          if (prevOverride != null) {
            _userOverrides[attendee.userId] = prevOverride;
          } else {
            _userOverrides.remove(attendee.userId);
          }
        }
        _actionError = apiErrorMessage(e);
        if (_pendingUsers.isEmpty && _dirtySinceRefresh) {
          _refreshRequestedAtSeq = _mutationSeq;
          _pendingRefresh = true;
          _dirtySinceRefresh = false;
          shouldRefresh = true;
        }
      });
      if (shouldRefresh) {
        ref.invalidate(classRosterProvider(_rosterKey));
        ref.invalidate(organizationDetailProvider(widget.orgId));
      }
    }
  }

  String _attendeeStatusLabel(String status) => switch (status.toUpperCase()) {
        'ATTENDED' => 'Presente',
        'NO_SHOW' => 'No-Show',
        'WAITLISTED' => 'Espera',
        'CONFIRMED' => 'Confirmado',
        _ => SpanishLabels.bookingStatusLabel(status),
      };

  Color _attendeeStatusColor(String status) => switch (status.toUpperCase()) {
        'ATTENDED' => AppTheme.success,
        'NO_SHOW' => AppTheme.error,
        'WAITLISTED' => AppTheme.warning,
        'CONFIRMED' => widget.brand.secondary,
        _ => AppTheme.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<ClassRoster>>(classRosterProvider(_rosterKey), (_, next) {
      if (!mounted || !_pendingRefresh) return;
      if (next is AsyncData<ClassRoster> && !next.isLoading && !next.isRefreshing) {
        setState(() {
          _userOverrides.removeWhere(
            (uid, entry) => !_pendingUsers.contains(uid) && entry.seq <= _refreshRequestedAtSeq,
          );
          _pendingRefresh = false;
        });
      }
    });
    final rosterAsync = ref.watch(classRosterProvider(_rosterKey));
    final cls = widget.gymClass;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Control de Asistencia',
                          style: AppTheme.label.copyWith(color: widget.brand.secondary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cls.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${DateFormat('EEE d MMM · HH:mm', 'es').format(cls.startTime)} · ${cls.coachName}${cls.room != null ? ' · ${cls.room}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Actualizar lista',
                    visualDensity: VisualDensity.compact,
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Cerrar asistencia',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: rosterAsync.when(
                  loading: () => const ListCardsSkeleton(
                    count: 4,
                    height: 68,
                    padding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  error: (e, _) {
                    final upgrade = parsePlanUpgradeError(e);
                    if (upgrade != null) {
                      return PlanUpgradeGateCard(
                        info: upgrade,
                        title: 'Control de Asistencia',
                      );
                    }
                    return ErrorState(apiErrorMessage(e), onRetry: _reload);
                  },
                  data: (fetched) {
                    final roster = _applyOverrides(fetched);
                    final totalBooked =
                        roster.confirmedCount + roster.attendedCount + roster.noShowCount;
                    final showUpFraction =
                        totalBooked > 0 ? (roster.attendedCount / totalBooked).clamp(0.0, 1.0) : 0.0;
                    final showUpPct = showUpFraction * 100.0;

                    return SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Live Show-Up Rate Banner
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              gradient: widget.brand.heroGradient,
                              border: Border.all(
                                color: widget.brand.primary.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'TASA DE ASISTENCIA EN VIVO',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTheme.label,
                                      ),
                                    ),
                                    AnimatedCounter(
                                      value: showUpPct,
                                      suffix: '%',
                                      duration: const Duration(milliseconds: 350),
                                      style: AppTheme.display(26, color: AppTheme.success),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                AnimatedProgressBar(
                                  value: showUpFraction,
                                  height: 7,
                                  color: AppTheme.success,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  totalBooked > 0
                                      ? '${roster.attendedCount} de $totalBooked plazas confirmadas han asistido'
                                      : 'Aún no hay reservas confirmadas para esta sesión',
                                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),

                          // 4 KPI Counters (2x2 grid — zero overflow on 360x640 @ 1.25x)
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Confirmados',
                                    value: roster.confirmedCount,
                                    color: widget.brand.secondary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Asistieron',
                                    value: roster.attendedCount,
                                    color: AppTheme.success,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Ausentes (No-Show)',
                                    value: roster.noShowCount,
                                    color: AppTheme.error,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Lista de espera',
                                    value: roster.waitlistCount,
                                    color: AppTheme.warning,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          if (_actionError != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppTheme.error.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppTheme.error),
                              ),
                              child: Text(
                                _actionError!,
                                style: const TextStyle(color: AppTheme.error, fontSize: 12),
                              ),
                            ),
                          ],

                          const SizedBox(height: 12),
                          if (roster.attendees.isEmpty)
                            const EmptyState(
                              icon: Icons.event_seat_rounded,
                              title: 'Sin inscritos todavía',
                              message:
                                  'Cuando los socios reserven plaza aparecerán aquí para pasar lista en 1 toque.',
                            )
                          else
                            for (final a in roster.attendees)
                              _buildAttendeeRow(a),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAttendeeRow(ClassAttendee a) {
    final statusColor = _attendeeStatusColor(a.status);
    final statusLabel = _attendeeStatusLabel(a.status);
    final busy = _pendingUsers.contains(a.userId);

    return AppCard(
      padding: const EdgeInsets.all(12),
      glow: a.isAttended ? AppTheme.success : (a.isNoShow ? AppTheme.error : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AvatarWidget(imageUrl: a.profileImageUrl, name: a.name, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    Text(
                      '@${a.username}'
                      '${a.membershipStatus != null && a.membershipStatus != 'ACTIVE' ? ' · ${SpanishLabels.membershipStatusLabel(a.membershipStatus)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (a.isWaitlisted)
            const Text(
              'En lista de espera · Se habilitará asistencia si queda plaza libre',
              style: TextStyle(fontSize: 11, color: AppTheme.warning),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  avatar: Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: a.isAttended ? pickOnColor(AppTheme.success) : AppTheme.success,
                  ),
                  label: Text(
                    'Asistió',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: a.isAttended ? pickOnColor(AppTheme.success) : AppTheme.textPrimary,
                    ),
                  ),
                  selectedColor: AppTheme.success,
                  selected: a.isAttended,
                  onSelected: busy ? null : (_) => _markAttendance(a, true),
                ),
                ChoiceChip(
                  avatar: Icon(
                    Icons.cancel_rounded,
                    size: 16,
                    color: a.isNoShow ? pickOnColor(AppTheme.error) : AppTheme.error,
                  ),
                  label: Text(
                    'Ausente',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: a.isNoShow ? pickOnColor(AppTheme.error) : AppTheme.textPrimary,
                    ),
                  ),
                  selectedColor: AppTheme.error,
                  selected: a.isNoShow,
                  onSelected: busy ? null : (_) => _markAttendance(a, false),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RosterStatBox extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _RosterStatBox({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text('$value', style: AppTheme.display(22, color: color)),
          ],
        ),
      );
}
