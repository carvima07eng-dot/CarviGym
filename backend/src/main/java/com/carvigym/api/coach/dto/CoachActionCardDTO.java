package com.carvigym.api.coach.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.Map;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class CoachActionCardDTO {
    private String type;
    private String title;
    private String description;
    private String route;
    private Map<String, Object> payload;
}
