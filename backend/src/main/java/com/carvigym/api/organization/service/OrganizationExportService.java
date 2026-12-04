package com.carvigym.api.organization.service;

import com.carvigym.api.organization.dto.B2bDashboardDTO;
import com.carvigym.api.organization.dto.CoachingAnalyticsDTO;
import com.carvigym.api.organization.dto.OrganizationMemberDTO;
import com.carvigym.api.organization.entity.Organization;
import com.carvigym.api.organization.entity.OrganizationFeature;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.util.HtmlUtils;

import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.Locale;

/**
 * Generates OWASP formula-safe KPI CSV exports (with UTF-8 BOM) and branded printable
 * HTML executive reports for club directors and corporate wellness leaders.
 */
@Service
@RequiredArgsConstructor
public class OrganizationExportService {

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationService organizationService;
    private final CoachingCrmService coachingCrmService;

    public record ExportPayload(String filename, String content) {}

    @Transactional(readOnly = true)
    public ExportPayload exportKpiCsv(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.CSV_EXPORT);

        B2bDashboardDTO dash = organizationService.getB2bDashboard(actor, orgId);
        StringBuilder csv = new StringBuilder("\uFEFF");
        csv.append("Seccion,Metrica_o_Socio,Valor_1,Valor_2,Valor_3,Valor_4,Detalle\n");

        csv.append(row("KPI", "Organizacion", org.getName(), org.getOrgType().name(), org.effectiveSubscriptionTier().name(), "", org.getCity()));
        csv.append(row("KPI", "Socios_Totales", dash.getTotalMembers(), "Activos:" + dash.getActiveMembers(), "Prueba:" + dash.getTrialMembers(), "Vencidos:" + dash.getExpiredMembers(), ""));
        csv.append(row("KPI", "MRR_Estimado_EUR", dash.getEstimatedMrrEur(), "MRR_En_Riesgo_EUR:" + dash.getMrrAtRiskEur(), "Plan_SaaS_EUR:" + dash.getSaasPlanMonthlyEur(), "", ""));
        csv.append(row("KPI", "Retencion_Pct", dash.getRetentionRatePct(), "Participacion_14d_Pct:" + dash.getActiveParticipationPct(), "Socios_En_Riesgo:" + dash.getAtRiskCount(), "", ""));
        csv.append(row("KPI", "Aforo_Actual", dash.getLiveOccupancy(), "Porcentaje:" + dash.getOccupancyPercent() + "%", "CheckIns_Hoy:" + dash.getCheckInsToday(), "CheckIns_7d:" + dash.getCheckInsLast7Days(), ""));

        for (B2bDashboardDTO.PeakHourDTO p : dash.getPeakHours()) {
            csv.append(row("HORA_PICO", p.getLabel(), p.getCheckIns(), "", "", "", "Ultimos 14 dias"));
        }
        for (OrganizationMemberDTO m : dash.getMembers()) {
            csv.append(row("SOCIO", m.getDisplayName(), m.getRole().name(), m.getMembershipStatus().name(),
                    m.getMonthlyPriceEur(), "Riesgo:" + m.getChurnRiskLevel() + "(" + m.getChurnRiskScore() + ")",
                    m.getChurnReason()));
        }

        return new ExportPayload("carvigym-kpi-" + org.getSlug() + ".csv", csv.toString());
    }

    @Transactional(readOnly = true)
    public ExportPayload exportExecutiveReportHtml(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.EXECUTIVE_HTML_REPORT);

        B2bDashboardDTO dash = organizationService.getB2bDashboard(actor, orgId);
        CoachingAnalyticsDTO coaching = org.effectiveSubscriptionTier().includes(OrganizationFeature.COACHING_CRM)
                ? coachingCrmService.getAnalytics(actor, orgId) : null;

        String name = HtmlUtils.htmlEscape(org.getName());
        String tagline = HtmlUtils.htmlEscape(org.getTagline() != null ? org.getTagline() : "Informe Ejecutivo de Rendimiento y Retención");
        String brand = sanitizeColor(org.getBrandColor(), "#7C5CFF");
        String accent = sanitizeColor(org.getSecondaryColor(), "#00D9FF");
        String generated = LocalDateTime.now().format(DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm"));

        StringBuilder html = new StringBuilder();
        html.append("<!DOCTYPE html><html lang=\"es\"><head><meta charset=\"UTF-8\">")
                .append("<title>Informe Ejecutivo · ").append(name).append("</title>")
                .append("<style>")
                .append("body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;margin:0;padding:32px;background:#f8fafc;color:#0f172a;}")
                .append(".header{background:linear-gradient(135deg,").append(brand).append(",").append(accent).append(");color:#fff;padding:28px 32px;border-radius:16px;margin-bottom:24px;}")
                .append(".grid{display:grid;grid-template-columns:repeat(4,1fr);gap:16px;margin-bottom:24px;}")
                .append(".card{background:#fff;border:1px solid #e2e8f0;border-radius:12px;padding:18px;}")
                .append(".metric{font-size:28px;font-weight:700;margin:6px 0;color:#0f172a;}")
                .append(".label{font-size:12px;text-transform:uppercase;letter-spacing:.05em;color:#64748b;}")
                .append("table{width:100%;border-collapse:collapse;background:#fff;border-radius:12px;overflow:hidden;margin-bottom:24px;border:1px solid #e2e8f0;}")
                .append("th,td{padding:12px 14px;text-align:left;border-bottom:1px solid #e2e8f0;font-size:14px;}")
                .append("th{background:#f1f5f9;font-weight:600;}")
                .append(".badge{display:inline-block;padding:3px 9px;border-radius:999px;font-size:12px;font-weight:600;}")
                .append(".CRITICAL{background:#fee2e2;color:#991b1b;}.HIGH{background:#ffedd5;color:#9a3412;}.MEDIUM{background:#fef9c3;color:#854d0e;}")
                .append("@media print{body{background:#fff;padding:0;}}")
                .append("</style></head><body>");

        html.append("<div class=\"header\">")
                .append("<h1 style=\"margin:0 0 6px 0;\">").append(name).append("</h1>")
                .append("<p style=\"margin:0;opacity:.92;\">").append(tagline).append("</p>")
                .append("<p style=\"margin:10px 0 0 0;font-size:12px;opacity:.85;\">Plan ")
                .append(HtmlUtils.htmlEscape(org.effectiveSubscriptionTier().name()))
                .append(" · Generado el ").append(generated).append("</p>")
                .append("</div>");

        html.append("<div class=\"grid\">")
                .append(kpiCard("MRR Estimado", formatEur(dash.getEstimatedMrrEur())))
                .append(kpiCard("MRR en Riesgo", formatEur(dash.getMrrAtRiskEur())))
                .append(kpiCard("Retención", dash.getRetentionRatePct() + "%"))
                .append(kpiCard("Participación 14d", dash.getActiveParticipationPct() + "%"))
                .append(kpiCard("Socios Totales", String.valueOf(dash.getTotalMembers())))
                .append(kpiCard("En Riesgo de Baja", String.valueOf(dash.getAtRiskCount())))
                .append(kpiCard("Check-ins Hoy", String.valueOf(dash.getCheckInsToday())))
                .append(kpiCard("Aforo en Vivo", dash.getLiveOccupancy() + " (" + dash.getOccupancyPercent() + "%)"))
                .append("</div>");

        if (coaching != null) {
            html.append("<h2>Impacto del Programa de Entrenamiento Personal (CRM)</h2>")
                    .append("<div class=\"grid\">")
                    .append(kpiCard("Socios con Coach", String.valueOf(coaching.getCoachedMemberCount())))
                    .append(kpiCard("Retención con Coach", coaching.getCoachedRetentionPct() + "%"))
                    .append(kpiCard("Retención sin Coach", coaching.getUncoachedRetentionPct() + "%"))
                    .append(kpiCard("Lift de Retención", (coaching.getRetentionLiftPct() >= 0 ? "+" : "") + coaching.getRetentionLiftPct() + " pp"))
                    .append("</div>");
        }

        html.append("<h2>Radar Prioritario de Retención</h2><table><thead><tr>")
                .append("<th>Socio</th><th>Estado</th><th>Cuota</th><th>Días Inactivo</th><th>Nivel Riesgo</th><th>Motivo</th>")
                .append("</tr></thead><tbody>");
        if (dash.getAtRiskMembers().isEmpty()) {
            html.append("<tr><td colspan=\"6\">Sin socios en riesgo de baja actualmente.</td></tr>");
        } else {
            for (OrganizationMemberDTO m : dash.getAtRiskMembers().stream().limit(15).toList()) {
                String level = HtmlUtils.htmlEscape(m.getChurnRiskLevel());
                html.append("<tr><td>").append(HtmlUtils.htmlEscape(m.getDisplayName())).append("</td>")
                        .append("<td>").append(HtmlUtils.htmlEscape(m.getMembershipStatus().name())).append("</td>")
                        .append("<td>").append(formatEur(m.getMonthlyPriceEur())).append("</td>")
                        .append("<td>").append(m.getDaysInactive()).append(" d</td>")
                        .append("<td><span class=\"badge ").append(level).append("\">").append(level).append("</span></td>")
                        .append("<td>").append(HtmlUtils.htmlEscape(m.getChurnReason())).append("</td></tr>");
            }
        }
        html.append("</tbody></table>");

        html.append("<h2>Distribución Horaria de Afluencia (14 días)</h2><table><thead><tr><th>Franja Horaria</th><th>Check-ins</th></tr></thead><tbody>");
        for (B2bDashboardDTO.PeakHourDTO p : dash.getPeakHours()) {
            html.append("<tr><td>").append(HtmlUtils.htmlEscape(p.getLabel())).append("</td><td>")
                    .append(p.getCheckIns()).append("</td></tr>");
        }
        html.append("</tbody></table>");

        if (!dash.getDepartments().isEmpty()) {
            html.append("<h2>Participación por Departamentos</h2><table><thead><tr>")
                    .append("<th>Departamento</th><th>Miembros</th><th>Activos 14d</th><th>Participación</th><th>Entrenos 30d</th>")
                    .append("</tr></thead><tbody>");
            for (B2bDashboardDTO.DepartmentStatDTO d : dash.getDepartments()) {
                html.append("<tr><td>").append(HtmlUtils.htmlEscape(d.getDepartment())).append("</td>")
                        .append("<td>").append(d.getMembers()).append("</td>")
                        .append("<td>").append(d.getActiveMembers()).append("</td>")
                        .append("<td>").append(d.getParticipationPct()).append("%</td>")
                        .append("<td>").append(d.getTotalWorkouts30d()).append("</td></tr>");
            }
            html.append("</tbody></table>");
        }

        html.append("</body></html>");
        return new ExportPayload("carvigym-executive-report-" + org.getSlug() + ".html", html.toString());
    }

    private static String row(Object... cols) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < cols.length; i++) {
            if (i > 0) sb.append(',');
            sb.append(OrganizationAccessGuard.csvCell(cols[i]));
        }
        return sb.append('\n').toString();
    }

    private static String kpiCard(String label, String value) {
        return "<div class=\"card\"><div class=\"label\">" + HtmlUtils.htmlEscape(label)
                + "</div><div class=\"metric\">" + HtmlUtils.htmlEscape(value) + "</div></div>";
    }

    private static String formatEur(Double value) {
        return value == null ? "—" : String.format(Locale.US, "%.1f €", value);
    }

    private static String sanitizeColor(String hex, String fallback) {
        return hex != null && hex.matches("^#[0-9A-Fa-f]{6}$") ? hex : fallback;
    }
}
