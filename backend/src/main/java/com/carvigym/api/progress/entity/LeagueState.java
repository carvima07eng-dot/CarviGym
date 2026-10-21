package com.carvigym.api.progress.entity;

import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;

/** Single row remembering which week is open, so a week missed while the server was off still closes. */
@Entity
@Table(name = "league_state")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
public class LeagueState {

    public static final long SINGLETON_ID = 1L;

    @Id
    private Long id;

    @Column(nullable = false)
    private LocalDate weekStart;
}
