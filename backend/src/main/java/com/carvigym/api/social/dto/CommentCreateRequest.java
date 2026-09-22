package com.carvigym.api.social.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CommentCreateRequest {
    @NotBlank(message = "El comentario es obligatorio")
    @Size(max = 500, message = "Máximo 500 caracteres")
    private String content;
}
