package com.carvigym.api.common.controller;

import com.carvigym.api.config.InstanceIdentity;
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

    @GetMapping
    public ResponseEntity<Map<String, Object>> health() {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("status", "UP");
        body.put("service", "carvigym");
        body.put("version", "4.0.0");
        body.put("instanceId", instanceIdentity.getInstanceId());
        if (instanceIdentity.getParentPid() != null) {
            body.put("parentPid", instanceIdentity.getParentPid());
        }
        return ResponseEntity.ok(body);
    }
}
