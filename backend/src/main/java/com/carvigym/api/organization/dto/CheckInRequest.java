package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CheckInRequest {
    /** Optional pass token scanned from member QR (either raw token or CGPASS:<code:token>). */
    @Size(max = 120)
    private String passCode;

    /** Optional member userId when staff checks in directly from roster. */
    private Long memberUserId;

    @Size(max = 20)
    private String method;
}
