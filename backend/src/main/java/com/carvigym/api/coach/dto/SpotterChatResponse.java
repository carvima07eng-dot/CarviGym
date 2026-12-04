package com.carvigym.api.coach.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class SpotterChatResponse {
    private String reply;
    private String source;
    private String suggestedAction;
}
