package com.carvigym.api.config;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.ApplicationContext;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/**
 * When launched by the desktop app (--carvigym.parent-pid=N), shut down as soon as that
 * process disappears, so a crashed or force-closed app never leaves an orphan server.
 */
@Slf4j
@Component
@RequiredArgsConstructor
@ConditionalOnProperty("carvigym.parent-pid")
public class ParentProcessWatcher {

    private final ApplicationContext context;
    private final org.springframework.core.env.Environment env;

    @Scheduled(fixedDelay = 3000, initialDelay = 3000)
    public void checkParent() {
        long pid = Long.parseLong(env.getRequiredProperty("carvigym.parent-pid"));
        boolean alive = ProcessHandle.of(pid).map(ProcessHandle::isAlive).orElse(false);
        if (!alive) {
            log.info("La aplicación de escritorio (pid {}) ya no está en ejecución. Apagando servidor.", pid);
            System.exit(SpringApplication.exit(context, () -> 0));
        }
    }
}
