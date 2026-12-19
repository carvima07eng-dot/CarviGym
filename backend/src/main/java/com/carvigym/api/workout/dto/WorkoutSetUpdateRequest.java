package com.carvigym.api.workout.dto;

import com.carvigym.api.workout.entity.SetType;
import com.fasterxml.jackson.annotation.JsonSetter;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class WorkoutSetUpdateRequest {

    @DecimalMin(value = "0.0", message = "El peso no puede ser negativo")
    @DecimalMax(value = "600.0", message = "El peso máximo permitido es 600 kg")
    private Double weight;

    @Min(value = 1, message = "Mínimo 1 repetición")
    @Max(value = 200, message = "Máximo 200 repeticiónes")
    private Integer reps;

    @DecimalMin(value = "1.0", message = "RPE mínimo 1.0")
    @DecimalMax(value = "10.0", message = "RPE máximo 10.0")
    private Double rpe;
    private boolean rpeSpecified;

    private SetType setType;

    @Size(max = 8, message = "El grupo de superserie no puede superar 8 caracteres")
    private String supersetGroup;
    private boolean supersetGroupSpecified;

    @Size(max = 255, message = "Las notas de la serie no pueden superar 255 caracteres")
    private String notes;
    private boolean notesSpecified;

    @Min(value = 0, message = "Puntuación técúnicas? mínima 0")
    @Max(value = 100, message = "Puntuación técúnicas? máxima 100")
    private Integer formScore;

    @DecimalMin(value = "0.0", message = "La velocidad media no puede ser negativa")
    @DecimalMax(value = "10.0", message = "Velocidad media fuera de rango")
    private Double avgVelocity;

    @Size(max = 500, message = "El feedback técnico no puede superar 500 caracteres")
    private String formFeedback;
    private boolean formFeedbackSpecified;

    @JsonSetter("rpe")
    public void setRpe(Double rpe) {
        this.rpe = rpe;
        this.rpeSpecified = true;
    }

    @JsonSetter("supersetGroup")
    public void setSupersetGroup(String supersetGroup) {
        this.supersetGroup = supersetGroup;
        this.supersetGroupSpecified = true;
    }

    @JsonSetter("notes")
    public void setNotes(String notes) {
        this.notes = notes;
        this.notesSpecified = true;
    }

    @JsonSetter("formFeedback")
    public void setFormFeedback(String formFeedback) {
        this.formFeedback = formFeedback;
        this.formFeedbackSpecified = true;
    }
}
