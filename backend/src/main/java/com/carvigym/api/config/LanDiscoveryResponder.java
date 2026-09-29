package com.carvigym.api.config;

import jakarta.annotation.PreDestroy;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.SocketException;
import java.nio.charset.StandardCharsets;

/**
 * Answers LAN broadcast probes ("CARVIGYM?") with "CARVIGYM:<port>" so phones can find the
 * desktop server after its IP changes (new Wi-Fi, hotspot, DHCP renewal).
 */
@Slf4j
@Component
@ConditionalOnProperty(name = "carvigym.discovery.enabled", havingValue = "true")
public class LanDiscoveryResponder {

    static final String PROBE = "CARVIGYM?";

    @Value("${carvigym.discovery.port:8089}")
    private int discoveryPort;

    @Value("${server.port:8080}")
    private int serverPort;

    private volatile DatagramSocket socket;

    @EventListener(ApplicationReadyEvent.class)
    public void start() {
        Thread thread = new Thread(this::listen, "lan-discovery");
        thread.setDaemon(true);
        thread.start();
    }

    private void listen() {
        try (DatagramSocket s = new DatagramSocket(discoveryPort)) {
            socket = s;
            log.info("Descubrimiento LAN escuchando en UDP {}", discoveryPort);
            byte[] buffer = new byte[64];
            byte[] reply = ("CARVIGYM:" + serverPort).getBytes(StandardCharsets.UTF_8);
            while (!s.isClosed()) {
                DatagramPacket probe = new DatagramPacket(buffer, buffer.length);
                s.receive(probe);
                String text = new String(probe.getData(), 0, probe.getLength(), StandardCharsets.UTF_8).trim();
                if (PROBE.equals(text)) {
                    s.send(new DatagramPacket(reply, reply.length, probe.getAddress(), probe.getPort()));
                }
            }
        } catch (SocketException e) {
            if (socket != null && !socket.isClosed()) {
                log.warn("Descubrimiento LAN no disponible: {}", e.getMessage());
            }
        } catch (Exception e) {
            log.warn("Descubrimiento LAN detenido: {}", e.getMessage());
        }
    }

    @PreDestroy
    public void stop() {
        DatagramSocket s = socket;
        if (s != null) s.close();
    }
}
