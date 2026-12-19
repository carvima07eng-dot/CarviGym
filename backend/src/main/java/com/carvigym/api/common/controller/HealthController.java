package com.carvigym.api.common.controller;

import com.carvigym.api.config.ClientIpResolver;
import com.carvigym.api.config.InstanceIdentity;
import jakarta.servlet.http.HttpServletRequest;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
@RequestMapping("/api/health")
@RequiredArgsConstructor
public class HealthController {

    private final InstanceIdentity instanceIdentity;
    private final ClientIpResolver clientIpResolver;

    @GetMapping
    public ResponseEntity<Map<String, Object>> health(HttpServletRequest request) {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("status", "UP");
        body.put("service", "carvigym");
        body.put("version", "4.0.0");
        // Needed by the local desktop/mobile discovery pairing flow.
        body.put("instanceId", instanceIdentity.getInstanceId());
        Long parentPid = instanceIdentity.getParentPid();
        // Desktop launcher contract only; avoid leaking local PID to LAN/public callers.
        if (parentPid != null
                && !clientIpResolver.hasProxyHeaders(request)
                && clientIpResolver.isLoopback(request.getRemoteAddr())) {
            body.put("parentPid", parentPid);
        }
        return ResponseEntity.ok(body);
    }
}
