package com.carvigym.api.config;

import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.ApplicationContext;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import java.util.concurrent.atomic.AtomicBoolean;

/**
 * When launched by the desktop app (--carvigym.parent-pid=N), shut down as soon as that
 * process disappears, so a crashed or force-closed app never leaves an orphan server.
 */
@Slf4j
@Component
@ConditionalOnProperty("carvigym.parent-pid")
public class ParentProcessWatcher {

    private final ApplicationContext context;
    private final Long parentPid;
    private final AtomicBoolean shuttingDown = new AtomicBoolean(false);

    public ParentProcessWatcher(ApplicationContext context,
                                @Value("${carvigym.parent-pid}") String rawPid) {
        this.context = context;
        Long parsed = null;
        try {
            long value = Long.parseLong(rawPid.trim());
            if (value > 0) parsed = value;
        } catch (NumberFormatException e) {
            log.warn("Valor inválido para carvigym.parent-pid: '{}'", rawPid);
        }
        this.parentPid = parsed;
    }

    @Scheduled(fixedDelay = 3000, initialDelay = 3000)
    public void checkParent() {
        if (parentPid == null || shuttingDown.get()) return;
        boolean alive = ProcessHandle.of(parentPid).map(ProcessHandle::isAlive).orElse(false);
        if (!alive && shuttingDown.compareAndSet(false, true)) {
            log.info("La aplicación de escritorio (pid {}) ya no está en ejecución. Apagando servidor.", parentPid);
            Thread shutdown = new Thread(() -> System.exit(SpringApplication.exit(context, () -> 0)), "parent-shutdown");
            shutdown.setDaemon(false);
            shutdown.start();
        }
    }
}
