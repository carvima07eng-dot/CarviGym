package com.carvigym.api.organization.entity;

public enum OrganizationFeature {
    // STARTER baseline features
    QR_ACCESS_PASS(SubscriptionTier.STARTER, "Pase QR digital y control de aforo en vivo"),
    CLASS_BOOKING_WAITLIST(SubscriptionTier.STARTER, "Reserva de clases con lista de espera automática"),
    DIGITAL_WAIVER_BASIC(SubscriptionTier.STARTER, "Exención digital y cuestionario PAR-Q+ estándar"),
    CLUB_ANNOUNCEMENTS(SubscriptionTier.STARTER, "Tablón de avisos y notificaciones del club"),

    // PRO commercial features
    CHURN_RADAR(SubscriptionTier.PRO, "Radar predictivo de bajas"),
    COACHING_CRM(SubscriptionTier.PRO, "CRM de Entrenadores y Dossier 360°"),
    CLUB_TEMPLATES(SubscriptionTier.PRO, "Plantillas compartidas de rutinas del club"),
    WALLBOARD(SubscriptionTier.PRO, "Modo TV Wallboard en tiempo real"),
    CSV_EXPORT(SubscriptionTier.PRO, "Exportación KPI en CSV"),
    EXECUTIVE_HTML_REPORT(SubscriptionTier.PRO, "Informe ejecutivo imprimible"),
    ORG_CHALLENGES(SubscriptionTier.PRO, "Retos privados de club y departamentos"),
    HR_ANALYTICS(SubscriptionTier.PRO, "Analítica de bienestar corporativo RRHH"),
    HR_EXPORT(SubscriptionTier.PRO, "Exportación de informe RRHH anonimizado"),
    CUSTOM_BRANDING(SubscriptionTier.PRO, "Personalización de logo y marca"),
    DIGITAL_WAIVER_CUSTOM(SubscriptionTier.PRO, "Plantillas personalizadas de exención y PAR-Q+"),
    PT_SESSION_PACKS(SubscriptionTier.PRO, "Bonos de entrenamiento personal y previsión de ingresos"),
    RETENTION_AUTOMATION(SubscriptionTier.PRO, "Playbooks automáticos de retención y ofertas win-back"),
    BROADCAST_TARGETING(SubscriptionTier.PRO, "Avisos segmentados por audiencia, prioridad y lectura"),
    STAFF_AUDIT_LOG(SubscriptionTier.PRO, "Registro inmutable de auditoría del personal"),

    // ENTERPRISE features
    MULTI_LOCATION(SubscriptionTier.ENTERPRISE, "Gestión multi-sede para cadenas"),
    COMPLIANCE_AUDIT_EXPORT(SubscriptionTier.ENTERPRISE, "Exportación avanzada de auditoría y cumplimiento");

    private final SubscriptionTier requiredTier;
    private final String label;

    OrganizationFeature(SubscriptionTier requiredTier, String label) {
        this.requiredTier = requiredTier;
        this.label = label;
    }

    public SubscriptionTier getRequiredTier() {
        return requiredTier;
    }

    public String getLabel() {
        return label;
    }
}
