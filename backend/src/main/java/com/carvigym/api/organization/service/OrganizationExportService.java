package com.carvigym.api.organization.service;

import com.carvigym.api.organization.dto.B2bDashboardDTO;
import com.carvigym.api.organization.dto.CoachingAnalyticsDTO;
import com.carvigym.api.organization.dto.OrganizationMemberDTO;
import com.carvigym.api.organization.entity.Organization;
import com.carvigym.api.organization.entity.OrganizationFeature;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.user.entity.User;
import com.google.zxing.EncodeHintType;
import com.google.zxing.WriterException;
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel;
import com.google.zxing.qrcode.encoder.ByteMatrix;
import com.google.zxing.qrcode.encoder.Encoder;
import com.google.zxing.qrcode.encoder.QRCode;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.util.HtmlUtils;

import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.Base64;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Generates OWASP formula-safe KPI CSV exports (with UTF-8 BOM), branded printable
 * HTML executive reports with embedded pure-SVG charts, and printable A4 QR wall posters
 * with per-response CSP nonces (zero inline event handlers).
 */
@Service
@RequiredArgsConstructor
public class OrganizationExportService {

    private static final SecureRandom NONCE_RANDOM = new SecureRandom();
    private static final String STRICT_REPORT_CSP =
            "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' data:; frame-ancestors 'none'";

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationService organizationService;
    private final CoachingCrmService coachingCrmService;
    private final OrganizationAuditService auditService;

    public record ExportPayload(String filename, String content, String cspHeader) {}

    @Transactional
    public ExportPayload exportKpiCsv(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.CSV_EXPORT);

        B2bDashboardDTO dash = organizationService.getB2bDashboard(actor, orgId);
        StringBuilder csv = new StringBuilder("\uFEFF");
        csv.append("Seccion,Metrica_o_Socio,Valor_1,Valor_2,Valor_3,Valor_4,Detalle\n");

        csv.append(row("KPI", "Organizacion", org.getName(), org.getOrgType().name(), org.effectiveSubscriptionTier().name(), "", org.getCity()));
        csv.append(row("KPI", "Socios_Totales", dash.getTotalMembers(), "Activos:" + dash.getActiveMembers(), "Prueba:" + dash.getTrialMembers(), "Vencidos:" + dash.getExpiredMembers(), ""));
        csv.append(row("KPI", "MRR_Estimado_EUR", dash.getEstimatedMrrEur(), "MRR_En_Riesgo_EUR:" + dash.getMrrAtRiskEur(), "MRR_Vencido_Recuperable_EUR:" + dash.getRecoverableExpiredMrrEur(), "Plan_SaaS_EUR:" + dash.getSaasPlanMonthlyEur(), ""));
        csv.append(row("KPI", "Retencion_Pct", dash.getRetentionRatePct(), "Participacion_14d_Pct:" + dash.getActiveParticipationPct(), "Socios_En_Riesgo:" + dash.getAtRiskCount(), "", ""));
        csv.append(row("KPI", "Aforo_Actual", dash.getLiveOccupancy(), "Porcentaje:" + dash.getOccupancyPercent() + "%", "CheckIns_Hoy:" + dash.getCheckInsToday(), "CheckIns_7d:" + dash.getCheckInsLast7Days(), ""));

        for (B2bDashboardDTO.PeakHourDTO p : dash.getPeakHours()) {
            csv.append(row("HORA_PICO", p.getLabel(), p.getCheckIns(), "", "", "", "Ultimos 14 dias"));
        }
        for (OrganizationMemberDTO m : dash.getMembers()) {
            csv.append(row("SOCIO", m.getDisplayName(), m.getRole().name(), m.getMembershipStatus().name(),
                    m.getMonthlyPriceEur(),
                    m.getChurnRiskLevel() != null ? "Riesgo:" + m.getChurnRiskLevel() + "(" + m.getChurnRiskScore() + ")" : "",
                    m.getChurnReason()));
        }

        auditService.record(org, actor, "KPI_CSV_EXPORTED", "ORGANIZATION", orgId,
                "Exportado informe KPI en formato CSV", Map.of("members", dash.getTotalMembers()));
        String safeSlug = OrganizationAccessGuard.sanitizeFilename(org.getSlug(), "org-" + orgId);
        return new ExportPayload("carvigym-kpi-" + safeSlug + ".csv", csv.toString(), null);
    }

    @Transactional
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
                .append(".charts-grid{display:grid;grid-template-columns:1.35fr 1fr;gap:18px;margin-bottom:24px;}")
                .append(".card{background:#fff;border:1px solid #e2e8f0;border-radius:12px;padding:18px;break-inside:avoid;}")
                .append(".chart-title{font-size:13px;font-weight:700;text-transform:uppercase;letter-spacing:.05em;color:#475569;margin:0 0 12px 0;}")
                .append(".metric{font-size:28px;font-weight:700;margin:6px 0;color:#0f172a;}")
                .append(".label{font-size:12px;text-transform:uppercase;letter-spacing:.05em;color:#64748b;}")
                .append("table{width:100%;border-collapse:collapse;background:#fff;border-radius:12px;overflow:hidden;margin-bottom:24px;border:1px solid #e2e8f0;}")
                .append("th,td{padding:12px 14px;text-align:left;border-bottom:1px solid #e2e8f0;font-size:14px;}")
                .append("th{background:#f1f5f9;font-weight:600;}")
                .append(".badge{display:inline-block;padding:3px 9px;border-radius:999px;font-size:12px;font-weight:600;}")
                .append(".CRITICAL{background:#fee2e2;color:#991b1b;}.HIGH{background:#ffedd5;color:#9a3412;}.MEDIUM{background:#fef9c3;color:#854d0e;}")
                .append("@media print{body{background:#fff;padding:0;-webkit-print-color-adjust:exact;print-color-adjust:exact;}.charts-grid{grid-template-columns:1.3fr 1fr;}}")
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

        // Embedded Pure-SVG Executive Visualizations (Zero external JS/CDN, prints crisply to PDF)
        html.append("<div class=\"charts-grid\">")
                .append("<div class=\"card\"><div class=\"chart-title\">Afluencia por Franja Horaria (14 días)</div>")
                .append(buildPeakHoursBarChartSvg(dash.getPeakHours(), brand, accent))
                .append("</div>")
                .append("<div class=\"card\"><div class=\"chart-title\">Salud de Membresías</div>")
                .append(buildMembershipHealthDonutSvg(dash, brand, accent))
                .append("</div>")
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
        auditService.record(org, actor, "EXECUTIVE_REPORT_EXPORTED", "ORGANIZATION", orgId,
                "Generado informe ejecutivo imprimible (HTML)", Map.of("members", dash.getTotalMembers()));
        String safeSlug = OrganizationAccessGuard.sanitizeFilename(org.getSlug(), "org-" + orgId);
        return new ExportPayload("carvigym-executive-report-" + safeSlug + ".html", html.toString(), STRICT_REPORT_CSP);
    }

    @Transactional
    public ExportPayload exportQrPosterHtml(User actor, Long orgId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();

        String name = HtmlUtils.htmlEscape(org.getName());
        String tagline = HtmlUtils.htmlEscape(org.getTagline() != null && !org.getTagline().isBlank()
                ? org.getTagline() : "Entrena conectado · Pase QR, Clases y Spotter IA");
        String inviteCode = HtmlUtils.htmlEscape(org.getInviteCode());
        String joinPayload = "CGJOIN:" + org.getInviteCode();
        String locationLine = buildLocationLine(org);
        String brand = sanitizeColor(org.getBrandColor(), "#7C5CFF");
        String accent = sanitizeColor(org.getSecondaryColor(), "#00D9FF");
        String monogram = buildMonogram(org.getName());
        String nonce = generateCspNonce();
        String posterCsp = "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' data:; script-src 'nonce-"
                + nonce + "'; frame-ancestors 'none'";

        StringBuilder html = new StringBuilder();
        html.append("<!DOCTYPE html><html lang=\"es\"><head><meta charset=\"UTF-8\">")
                .append("<title>Cartel QR · ").append(name).append("</title>")
                .append("<style>")
                .append("@page{size:A4 portrait;margin:10mm;}")
                .append("*{box-sizing:border-box;}")
                .append("body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;margin:0;padding:24px;background:#0f172a;color:#0f172a;display:flex;flex-direction:column;align-items:center;}")
                .append(".toolbar{width:100%;max-width:780px;display:flex;justify-content:space-between;align-items:center;margin-bottom:16px;color:#e2e8f0;}")
                .append(".print-btn{background:linear-gradient(135deg,").append(brand).append(",").append(accent).append(");color:#fff;border:none;padding:12px 22px;border-radius:10px;font-size:15px;font-weight:700;cursor:pointer;box-shadow:0 8px 24px rgba(0,0,0,.35);}")
                .append(".poster{width:100%;max-width:780px;min-height:1040px;background:#ffffff;border-radius:24px;overflow:hidden;box-shadow:0 24px 60px rgba(0,0,0,.45);display:flex;flex-direction:column;justify-content:space-between;}")
                .append(".hero{background:linear-gradient(135deg,").append(brand).append(" 0%,").append(accent).append(" 100%);color:#fff;padding:42px 44px 36px;text-align:center;}")
                .append(".hero-monogram{width:54px;height:54px;border-radius:16px;background:rgba(255,255,255,.22);border:2px solid rgba(255,255,255,.45);display:inline-flex;align-items:center;justify-content:center;font-size:20px;font-weight:900;letter-spacing:.04em;margin-bottom:12px;}")
                .append(".pill{display:inline-block;padding:6px 16px;border-radius:999px;background:rgba(255,255,255,.18);font-size:12px;font-weight:700;letter-spacing:.12em;text-transform:uppercase;margin-bottom:14px;}")
                .append(".club-name{font-size:40px;font-weight:900;margin:0 0 8px 0;letter-spacing:-.02em;line-height:1.1;}")
                .append(".club-tagline{font-size:17px;margin:0;opacity:.94;}")
                .append(".body{padding:36px 44px;text-align:center;flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;}")
                .append(".qr-frame{padding:22px;border-radius:24px;border:3px solid ").append(brand).append(";background:#fff;box-shadow:0 12px 32px rgba(15,23,42,.08);margin-bottom:24px;display:inline-block;}")
                .append(".code-label{font-size:13px;font-weight:700;letter-spacing:.14em;text-transform:uppercase;color:#64748b;margin-bottom:8px;}")
                .append(".code-box{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:48px;font-weight:900;letter-spacing:.12em;color:#0f172a;background:#f1f5f9;border:2px dashed ").append(brand).append(";border-radius:16px;padding:16px 36px;margin-bottom:10px;}")
                .append(".payload{font-size:12px;color:#64748b;font-family:ui-monospace,monospace;margin-bottom:28px;}")
                .append(".steps{display:grid;grid-template-columns:repeat(3,1fr);gap:16px;width:100%;text-align:left;}")
                .append(".step{background:#f8fafc;border:1px solid #e2e8f0;border-radius:14px;padding:16px;}")
                .append(".step-num{width:30px;height:30px;border-radius:50%;background:").append(brand).append(";color:#fff;font-weight:800;display:flex;align-items:center;justify-content:center;font-size:14px;margin-bottom:10px;}")
                .append(".step h3{margin:0 0 6px 0;font-size:14px;color:#0f172a;}")
                .append(".step p{margin:0;font-size:12.5px;color:#475569;line-height:1.45;}")
                .append(".footer{background:#0f172a;color:#cbd5e1;padding:18px 44px;display:flex;justify-content:space-between;align-items:center;font-size:12.5px;}")
                .append("@media print{body{background:#fff;padding:0;-webkit-print-color-adjust:exact;print-color-adjust:exact;}.no-print{display:none !important;}.poster{box-shadow:none;border-radius:0;max-width:none;min-height:275mm;}}")
                .append("</style></head><body>");

        html.append("<div class=\"toolbar no-print\">")
                .append("<div><strong>CarviGym Clubs OS</strong> · Cartel A4 listo para recepción y sala</div>")
                .append("<button id=\"print-btn\" type=\"button\" class=\"print-btn\">Imprimir / Guardar PDF (A4)</button>")
                .append("</div>");

        html.append("<main class=\"poster\">")
                .append("<header class=\"hero\">")
                .append("<div><span class=\"hero-monogram\">").append(HtmlUtils.htmlEscape(monogram)).append("</span></div>")
                .append("<div class=\"pill\">Club Conectado · CarviGym</div>")
                .append("<h1 class=\"club-name\">").append(name).append("</h1>")
                .append("<p class=\"club-tagline\">").append(tagline).append("</p>")
                .append("</header>");

        html.append("<section class=\"body\">")
                .append("<div class=\"qr-frame\">")
                .append(buildBrandedQrBadgeSvg(joinPayload, brand, monogram))
                .append("</div>")
                .append("<div class=\"code-label\">Código de Invitación del Club</div>")
                .append("<div class=\"code-box\">").append(inviteCode).append("</div>")
                .append("<div class=\"payload\">").append(HtmlUtils.htmlEscape(joinPayload)).append("</div>")
                .append("<div class=\"steps\">")
                .append("<div class=\"step\"><div class=\"step-num\">1</div><h3>Abre CarviGym</h3><p>Accede desde la app móvil o web e inicia sesión con tu cuenta de atleta.</p></div>")
                .append("<div class=\"step\"><div class=\"step-num\">2</div><h3>Únete al Club</h3><p>Entra en <strong>Clubes</strong> e introduce el código <strong>").append(inviteCode).append("</strong>.</p></div>")
                .append("<div class=\"step\"><div class=\"step-num\">3</div><h3>Activa tu Pase QR</h3><p>Ficha entrada en recepción, reserva clases y compite en el ranking del club.</p></div>")
                .append("</div>")
                .append("</section>");

        html.append("<footer class=\"footer\">")
                .append("<span><strong>").append(name).append("</strong>")
                .append(locationLine.isEmpty() ? "" : " · " + HtmlUtils.htmlEscape(locationLine))
                .append("</span>")
                .append("<span>Powered by CarviGym Clubs OS</span>")
                .append("</footer></main>")
                .append("<script nonce=\"").append(nonce)
                .append("\">document.getElementById('print-btn')?.addEventListener('click',function(){window.print();});</script>")
                .append("</body></html>");

        String safeSlug = OrganizationAccessGuard.sanitizeFilename(org.getSlug(), "org-" + orgId);
        return new ExportPayload("carvigym-qr-poster-" + safeSlug + ".html", html.toString(), posterCsp);
    }

    private static String generateCspNonce() {
        byte[] bytes = new byte[18];
        NONCE_RANDOM.nextBytes(bytes);
        return Base64.getEncoder().encodeToString(bytes);
    }

    // ------------------------------------------------------------------ Pure Inline SVG Generators

    private static String buildPeakHoursBarChartSvg(List<B2bDashboardDTO.PeakHourDTO> peakHours,
                                                    String brand, String accent) {
        int width = 520;
        int height = 210;
        int padLeft = 34;
        int padRight = 14;
        int padTop = 24;
        int padBottom = 34;
        int chartW = width - padLeft - padRight;
        int chartH = height - padTop - padBottom;

        long maxVal = 1;
        if (peakHours != null) {
            for (B2bDashboardDTO.PeakHourDTO p : peakHours) {
                if (p.getCheckIns() > maxVal) maxVal = p.getCheckIns();
            }
        }

        StringBuilder svg = new StringBuilder();
        svg.append("<svg viewBox=\"0 0 ").append(width).append(" ").append(height)
                .append("\" width=\"100%\" height=\"210\" role=\"img\" aria-label=\"Gráfico de Afluencia por Franja Horaria\" xmlns=\"http://www.w3.org/2000/svg\">")
                .append("<defs><linearGradient id=\"peakBarGrad\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\">")
                .append("<stop offset=\"0%\" stop-color=\"").append(brand).append("\"/>")
                .append("<stop offset=\"100%\" stop-color=\"").append(accent).append("\"/>")
                .append("</linearGradient></defs>");

        // Horizontal gridlines
        for (int g = 0; g <= 3; g++) {
            int y = padTop + (chartH * g) / 3;
            svg.append("<line x1=\"").append(padLeft).append("\" y1=\"").append(y)
                    .append("\" x2=\"").append(width - padRight).append("\" y2=\"").append(y)
                    .append("\" stroke=\"#e2e8f0\" stroke-dasharray=\"3 3\"/>");
        }

        if (peakHours != null && !peakHours.isEmpty()) {
            int n = peakHours.size();
            double slotW = (double) chartW / n;
            double barW = Math.min(44.0, slotW * 0.58);
            for (int i = 0; i < n; i++) {
                B2bDashboardDTO.PeakHourDTO p = peakHours.get(i);
                long val = Math.max(0, p.getCheckIns());
                double barH = val == 0 ? 3.0 : Math.max(6.0, ((double) val / maxVal) * chartH);
                double x = padLeft + i * slotW + (slotW - barW) / 2.0;
                double y = padTop + chartH - barH;
                double cx = x + barW / 2.0;

                svg.append("<rect x=\"").append(fmt(x)).append("\" y=\"").append(fmt(y))
                        .append("\" width=\"").append(fmt(barW)).append("\" height=\"").append(fmt(barH))
                        .append("\" rx=\"6\" fill=\"").append(val == 0 ? "#cbd5e1" : "url(#peakBarGrad)").append("\"/>");
                svg.append("<text x=\"").append(fmt(cx)).append("\" y=\"").append(fmt(y - 6))
                        .append("\" text-anchor=\"middle\" font-size=\"11\" font-weight=\"700\" fill=\"#334155\">")
                        .append(val).append("</text>");
                svg.append("<text x=\"").append(fmt(cx)).append("\" y=\"").append(height - 10)
                        .append("\" text-anchor=\"middle\" font-size=\"11\" fill=\"#64748b\">")
                        .append(HtmlUtils.htmlEscape(p.getLabel())).append("</text>");
            }
        }
        svg.append("</svg>");
        return svg.toString();
    }

    private static String buildMembershipHealthDonutSvg(B2bDashboardDTO dash, String brand, String accent) {
        long total = Math.max(0, dash.getTotalMembers());
        long active = Math.max(0, dash.getActiveMembers());
        long trial = Math.max(0, dash.getTrialMembers());
        long expired = Math.max(0, dash.getExpiredMembers());
        long other = Math.max(0, total - active - trial - expired);

        double cx = 92.0;
        double cy = 102.0;
        double r = 64.0;
        double circ = 2.0 * Math.PI * r;

        long[] counts = {active, trial, expired, other};
        String[] colors = {"#10b981", accent, "#ef4444", "#f59e0b"};
        String[] labels = {"Activos", "Prueba", "Vencidos", "Pausa / Pend."};

        StringBuilder svg = new StringBuilder();
        svg.append("<svg viewBox=\"0 0 360 210\" width=\"100%\" height=\"210\" role=\"img\" aria-label=\"Gráfico de Salud de Membresías\" xmlns=\"http://www.w3.org/2000/svg\">");
        svg.append("<circle cx=\"").append(fmt(cx)).append("\" cy=\"").append(fmt(cy)).append("\" r=\"").append(fmt(r))
                .append("\" fill=\"none\" stroke=\"#e2e8f0\" stroke-width=\"22\"/>");

        if (total > 0) {
            double offset = 0.0;
            for (int i = 0; i < counts.length; i++) {
                if (counts[i] <= 0) continue;
                double segLen = ((double) counts[i] / total) * circ;
                svg.append("<circle cx=\"").append(fmt(cx)).append("\" cy=\"").append(fmt(cy))
                        .append("\" r=\"").append(fmt(r)).append("\" fill=\"none\" stroke=\"").append(colors[i])
                        .append("\" stroke-width=\"22\" stroke-dasharray=\"")
                        .append(fmt(segLen)).append(" ").append(fmt(Math.max(0.0, circ - segLen)))
                        .append("\" stroke-dashoffset=\"").append(fmt(-offset))
                        .append("\" transform=\"rotate(-90 ").append(fmt(cx)).append(" ").append(fmt(cy)).append(")\"/>");
                offset += segLen;
            }
        }

        svg.append("<text x=\"").append(fmt(cx)).append("\" y=\"").append(fmt(cy - 2))
                .append("\" text-anchor=\"middle\" font-size=\"20\" font-weight=\"800\" fill=\"#0f172a\">")
                .append(HtmlUtils.htmlEscape(dash.getRetentionRatePct() + "%")).append("</text>");
        svg.append("<text x=\"").append(fmt(cx)).append("\" y=\"").append(fmt(cy + 16))
                .append("\" text-anchor=\"middle\" font-size=\"10.5\" font-weight=\"600\" fill=\"#64748b\">Retención</text>");

        // Legend
        int lx = 188;
        int ly = 48;
        for (int i = 0; i < counts.length; i++) {
            int rowY = ly + i * 34;
            double pct = total > 0 ? Math.round((counts[i] * 1000.0) / total) / 10.0 : 0.0;
            svg.append("<rect x=\"").append(lx).append("\" y=\"").append(rowY - 10)
                    .append("\" width=\"12\" height=\"12\" rx=\"3\" fill=\"").append(colors[i]).append("\"/>");
            svg.append("<text x=\"").append(lx + 20).append("\" y=\"").append(rowY)
                    .append("\" font-size=\"12.5\" font-weight=\"600\" fill=\"#1e293b\">")
                    .append(labels[i]).append(": ").append(counts[i]).append("</text>");
            svg.append("<text x=\"").append(lx + 20).append("\" y=\"").append(rowY + 14)
                    .append("\" font-size=\"11\" fill=\"#64748b\">").append(pct).append("% del club</text>");
        }
        svg.append("</svg>");
        return svg.toString();
    }

    /**
     * Generates a genuine, scannable ISO/IEC 18004 QR code inline SVG using ZXing
     * at Error Correction Level H (UTF-8) with a standard 4-module white quiet zone
     * and crisp, unobstructed dark modules for instant scanning from 3+ meters away.
     */
    static String buildBrandedQrBadgeSvg(String payload, String primaryHex, String monogram) {
        if (payload == null || payload.isBlank()) {
            throw new IllegalArgumentException("El contenido del código QR no puede estar vacío.");
        }
        try {
            Map<EncodeHintType, Object> hints = Map.of(
                    EncodeHintType.CHARACTER_SET, StandardCharsets.UTF_8.name());
            QRCode qrCode = Encoder.encode(payload, ErrorCorrectionLevel.H, hints);
            ByteMatrix matrix = qrCode.getMatrix();
            if (matrix == null) {
                throw new IllegalStateException("La matriz QR generada es nula.");
            }
            int matrixWidth = matrix.getWidth();
            int matrixHeight = matrix.getHeight();
            int quietZone = 4;
            int totalWidth = matrixWidth + quietZone * 2;
            int totalHeight = matrixHeight + quietZone * 2;

            StringBuilder svg = new StringBuilder(matrixWidth * matrixHeight * 18);
            svg.append("<svg viewBox=\"0 0 ").append(totalWidth).append(" ").append(totalHeight)
                    .append("\" width=\"256\" height=\"256\" shape-rendering=\"crispEdges\"")
                    .append(" role=\"img\" aria-label=\"Código QR ISO/IEC 18004 del club\"")
                    .append(" xmlns=\"http://www.w3.org/2000/svg\">")
                    .append("<rect x=\"0\" y=\"0\" width=\"").append(totalWidth)
                    .append("\" height=\"").append(totalHeight).append("\" fill=\"#ffffff\"/>");

            for (int y = 0; y < matrixHeight; y++) {
                for (int x = 0; x < matrixWidth; x++) {
                    if (matrix.get(x, y) == 1) {
                        svg.append("<rect x=\"").append(x + quietZone)
                                .append("\" y=\"").append(y + quietZone)
                                .append("\" width=\"1\" height=\"1\" fill=\"#0f172a\"/>");
                    }
                }
            }
            svg.append("</svg>");
            return svg.toString();
        } catch (WriterException e) {
            throw new IllegalStateException("No se pudo codificar el código QR ISO/IEC 18004.", e);
        }
    }

    private static String buildMonogram(String orgName) {
        if (orgName == null || orgName.isBlank()) return "CG";
        String[] rawWords = orgName.trim().split("\\s+");
        StringBuilder initials = new StringBuilder(2);
        String firstClean = "";
        for (String w : rawWords) {
            String clean = w.replaceAll("[^\\p{L}\\p{N}]", "");
            if (clean.isEmpty()) continue;
            if (firstClean.isEmpty()) firstClean = clean;
            initials.append(Character.toUpperCase(clean.charAt(0)));
            if (initials.length() == 2) return initials.toString();
        }
        if (firstClean.length() >= 2) return firstClean.substring(0, 2).toUpperCase(Locale.ROOT);
        return firstClean.isEmpty() ? "CG" : firstClean.toUpperCase(Locale.ROOT);
    }

    private static String buildLocationLine(Organization org) {
        String city = org.getCity() != null ? org.getCity().trim() : "";
        String address = org.getAddress() != null ? org.getAddress().trim() : "";
        if (!address.isEmpty() && !city.isEmpty()) return address + ", " + city;
        if (!address.isEmpty()) return address;
        return city;
    }

    private static String fmt(double v) {
        return String.format(Locale.US, "%.1f", v);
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
