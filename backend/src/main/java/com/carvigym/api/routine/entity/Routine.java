package com.carvigym.api.routine.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;

@Entity
@Table(name = "routines")
@Getter @Setter @NoArgsConstructor @AllArgsConstructor @Builder
public class Routine {

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "creator_id", nullable = false)
    private User creator;

    @Column(nullable = false)
    private String name;

    private String description;

    @Builder.Default @Column(nullable = false)
    private Boolean isPublic = false;

    @Builder.Default @Column(nullable = false)
    private Integer timesImported = 0;

    @CreationTimestamp @Column(updatable = false)
    private LocalDateTime createdAt;

    @Builder.Default
    @OneToMany(mappedBy = "routine", cascade = CascadeType.ALL, orphanRemoval = true)
    private List<RoutineExercise> exercises = new ArrayList<>();
}
