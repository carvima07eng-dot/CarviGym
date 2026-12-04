package com.carvigym.api.organization.entity;

public enum OrganizationFeature {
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
    MULTI_LOCATION(SubscriptionTier.ENTERPRISE, "Gestión multi-sede para cadenas");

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
