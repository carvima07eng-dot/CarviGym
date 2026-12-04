package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

import java.time.LocalDate;
import java.util.List;

@Data
public class CreateRecurringClassesRequest {

    @NotBlank
    @Size(min = 2, max = 120)
    private String title;

    @Size(max = 400)
    private String description;

    @NotBlank
    @Size(max = 30)
    private String category;

    @NotBlank
    @Size(max = 80)
    private String coachName;

    private Long coachUserId;

    @Size(max = 60)
    private String room;

    @Min(1)
    @Max(300)
    private Integer capacity = 20;

    @Min(15)
    @Max(180)
    private Integer durationMinutes = 50;

    @NotNull
    private LocalDate startDate;

    @NotBlank
    @Pattern(regexp = "^([01]\\d|2[0-3]):[0-5]\\d$", message = "La hora debe tener formato HH:mm (00:00 - 23:59)")
    private String startTimeOfDay;

    @NotEmpty
    @Size(max = 7)
    private List<@NotNull @Min(1) @Max(7) Integer> daysOfWeek;

    @NotNull
    @Min(1)
    @Max(8)
    private Integer weeks = 4;
}
