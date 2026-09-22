package com.carvigym.api.social.dto;

import com.carvigym.api.social.entity.PostType;
import com.carvigym.api.social.entity.PostVisibility;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class PostCreateRequest {
    @NotBlank(message = "El contenido es obligatorio")
    @Size(max = 1000, message = "Máximo 1000 caracteres")
    private String content;

    private PostType postType;
    private Long referenceId;
    private PostVisibility visibility;
}
