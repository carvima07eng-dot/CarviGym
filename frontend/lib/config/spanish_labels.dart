import 'package:flutter/material.dart';
import 'theme.dart';

/// Centralized Spanish localization helpers for backend B2B, CRM, Wellness & Club enums.
/// Ensures raw uppercase English enum strings never leak into user-facing UI.
abstract final class SpanishLabels {
  // ------------------------------------------------------------------ MembershipStatus

  static String membershipStatusLabel(String? status) => switch (status?.toUpperCase()) {
        'ACTIVE' => 'Activo',
        'TRIAL' => 'Prueba',
        'PENDING' => 'Pendiente',
        'PAUSED' => 'Pausado',
        'EXPIRED' => 'Vencido',
        'LEFT' => 'Baja',
        _ => 'Sin estado',
      };

  static Color membershipStatusColor(String? status) => switch (status?.toUpperCase()) {
        'ACTIVE' => AppTheme.success,
        'TRIAL' => AppTheme.accent,
        'PENDING' => AppTheme.warning,
        'PAUSED' => AppTheme.textSecondary,
        'EXPIRED' => AppTheme.error,
        'LEFT' => AppTheme.textMuted,
        _ => AppTheme.textSecondary,
      };

  // ------------------------------------------------------------------ OrganizationRole

  static String roleLabel(String? role, {String? orgType}) => switch (role?.toUpperCase()) {
        'OWNER' => 'Propietario',
        'ADMIN' => 'Administrador',
        'COACH' => 'Entrenador',
        'MEMBER' => memberSingularLabel(orgType),
        _ => 'Miembro',
      };

  static Color roleColor(String? role) => switch (role?.toUpperCase()) {
        'OWNER' => AppTheme.warning,
        'ADMIN' => AppTheme.primary,
        'COACH' => AppTheme.accent,
        'MEMBER' => AppTheme.textSecondary,
        _ => AppTheme.textMuted,
      };

  static String memberSingularLabel(String? orgType) => switch (orgType?.toUpperCase()) {
        'CORPORATE' => 'Empleado',
        'STUDIO' => 'Atleta',
        _ => 'Socio',
      };

  static String memberPluralLabel(String? orgType) => switch (orgType?.toUpperCase()) {
        'CORPORATE' => 'Empleados',
        'STUDIO' => 'Atletas',
        _ => 'Socios',
      };

  // ------------------------------------------------------------------ OrganizationType

  static String orgTypeLabel(String? orgType) => switch (orgType?.toUpperCase()) {
        'GYM' => 'Gimnasio',
        'CORPORATE' => 'Empresa / RRHH',
        'STUDIO' => 'Estudio Boutique',
        'CHAIN' => 'Cadena Multi-Sede',
        _ => 'Organización',
      };

  static Color orgTypeColor(String? orgType) => switch (orgType?.toUpperCase()) {
        'GYM' => AppTheme.primary,
        'CORPORATE' => AppTheme.success,
        'STUDIO' => AppTheme.hot,
        'CHAIN' => AppTheme.accent,
        _ => AppTheme.primary,
      };

  static IconData orgTypeIcon(String? orgType) => switch (orgType?.toUpperCase()) {
        'GYM' => Icons.fitness_center_rounded,
        'CORPORATE' => Icons.business_center_rounded,
        'STUDIO' => Icons.bolt_rounded,
        'CHAIN' => Icons.hub_rounded,
        _ => Icons.apartment_rounded,
      };

  // ------------------------------------------------------------------ ChurnRiskLevel

  static String churnRiskLabel(String? level) => switch (level?.toUpperCase()) {
        'LOW' => 'Bajo',
        'MEDIUM' => 'Medio',
        'HIGH' => 'Alto',
        'CRITICAL' => 'Crítico',
        'STAFF' => 'Equipo',
        'PENDING' => 'Pendiente',
        _ => 'Sin datos',
      };

  static Color churnRiskColor(String? level) => switch (level?.toUpperCase()) {
        'LOW' => AppTheme.success,
        'MEDIUM' => AppTheme.warning,
        'HIGH' => AppTheme.fire,
        'CRITICAL' => AppTheme.error,
        'STAFF' => AppTheme.accent,
        'PENDING' => AppTheme.warning,
        _ => AppTheme.textMuted,
      };

  // ------------------------------------------------------------------ ClassCategory

  static String classCategoryLabel(String? category) => switch (category?.toUpperCase()) {
        'STRENGTH' => 'Fuerza',
        'HIIT' => 'HIIT',
        'YOGA' => 'Yoga',
        'PILATES' => 'Pilates',
        'SPINNING' || 'CYCLING' => 'Ciclismo Indoor',
        'BOXING' => 'Boxeo',
        'CROSSFIT' || 'CROSSTRAINING' || 'CROSS_TRAINING' => 'CrossTraining',
        'MOBILITY' => 'Movilidad',
        'CARDIO' => 'Cardio',
        'FUNCTIONAL' => 'Funcional',
        'RECOVERY' => 'Recuperación',
        'WELLNESS' => 'Bienestar',
        'GENERAL' || 'OTHER' => 'General',
        _ => 'Clase',
      };

  static Color classCategoryColor(String? category) => switch (category?.toUpperCase()) {
        'STRENGTH' => AppTheme.primary,
        'HIIT' => AppTheme.fire,
        'YOGA' || 'PILATES' || 'MOBILITY' || 'RECOVERY' || 'WELLNESS' => AppTheme.success,
        'SPINNING' || 'CYCLING' || 'CARDIO' => AppTheme.accent,
        'BOXING' || 'CROSSFIT' || 'CROSSTRAINING' || 'CROSS_TRAINING' => AppTheme.hot,
        'FUNCTIONAL' => AppTheme.warning,
        _ => AppTheme.primary,
      };

  // ------------------------------------------------------------------ CheckInMethod

  static String checkInMethodLabel(String? method) => switch (method?.toUpperCase()) {
        'QR' => 'Pase QR',
        'MANUAL' => 'Manual',
        'KIOSK' => 'Quiosco',
        'NFC' => 'NFC',
        'STAFF' => 'Recepción',
        'SELF' => 'Auto check-in',
        'APP' => 'App móvil',
        _ => 'Acceso',
      };

  // ------------------------------------------------------------------ SubscriptionTier

  static String subscriptionTierLabel(String? tier) => switch (tier?.toUpperCase()) {
        'STARTER' => 'Starter',
        'PRO' => 'Pro',
        'ENTERPRISE' => 'Enterprise',
        _ => 'Starter',
      };

  static Color subscriptionTierColor(String? tier) => switch (tier?.toUpperCase()) {
        'STARTER' => AppTheme.accent,
        'PRO' => AppTheme.primary,
        'ENTERPRISE' => AppTheme.warning,
        _ => AppTheme.textSecondary,
      };

  // ------------------------------------------------------------------ BookingStatus & CRM helpers

  static String bookingStatusLabel(String? status) => switch (status?.toUpperCase()) {
        'CONFIRMED' => 'Confirmada',
        'WAITLISTED' => 'Lista de espera',
        'CANCELLED' => 'Cancelada',
        'ATTENDED' => 'Asistida',
        _ => 'Sin reserva',
      };

  static Color bookingStatusColor(String? status) => switch (status?.toUpperCase()) {
        'CONFIRMED' || 'ATTENDED' => AppTheme.success,
        'WAITLISTED' => AppTheme.warning,
        'CANCELLED' => AppTheme.error,
        _ => AppTheme.textSecondary,
      };

  static String noteCategoryLabel(String? category) => switch (category?.toUpperCase()) {
        'GENERAL' => 'General',
        'TECHNIQUE' => 'Técnica',
        'NUTRITION' => 'Nutrición',
        'INJURY' => 'Lesión / Molestia',
        'CHECKIN' => 'Seguimiento',
        'GOAL' => 'Objetivo',
        _ => 'Nota',
      };

  static Color noteCategoryColor(String? category) => switch (category?.toUpperCase()) {
        'TECHNIQUE' => AppTheme.accent,
        'NUTRITION' => AppTheme.success,
        'INJURY' => AppTheme.error,
        'CHECKIN' => AppTheme.primary,
        'GOAL' => AppTheme.warning,
        _ => AppTheme.textSecondary,
      };

  static String noteVisibilityLabel(String? visibility) => switch (visibility?.toUpperCase()) {
        'SHARED_WITH_CLIENT' => 'Compartida con cliente',
        'STAFF_ONLY' => 'Solo equipo',
        _ => 'Solo equipo',
      };

  static String nudgeTypeLabel(String? nudgeType) => switch (nudgeType?.toUpperCase()) {
        'CHECKIN' => 'Check-in',
        'PRAISE' => 'Reconocimiento',
        'RETENTION' => 'Retención',
        'TECHNIQUE' => 'Técnica',
        'GOAL_REVIEW' => 'Revisión de objetivo',
        _ => 'Aviso',
      };

  static String billingCycleLabel(String? cycle) => switch (cycle?.toUpperCase()) {
        'ANNUAL' => 'Anual',
        'MONTHLY' => 'Mensual',
        _ => 'Mensual',
      };

  static String quoteStatusLabel(String? status) => switch (status?.toUpperCase()) {
        'NEW' => 'Nueva',
        'PENDING' => 'Pendiente',
        'CONTACTED' => 'Contactado',
        'APPROVED' => 'Aprobado',
        'CLOSED' => 'Cerrado',
        _ => 'Nueva',
      };
}
