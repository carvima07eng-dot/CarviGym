package com.carvigym.api.config;

import jakarta.annotation.PreDestroy;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.SocketException;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Answers LAN broadcast probes ("CARVIGYM?") with "CARVIGYM:<port>:<instanceId>" so phones can
 * find the desktop server after its IP changes (new Wi-Fi, hotspot, DHCP renewal).
 * Ignores non-private/non-loopback sources and rate-limits replies to 5/s per IP.
 */
@Slf4j
@Component
@RequiredArgsConstructor
@ConditionalOnProperty(name = "carvigym.discovery.enabled", havingValue = "true")
public class LanDiscoveryResponder {

    static final String PROBE = "CARVIGYM?";
    private static final int MAX_REPLIES_PER_SECOND_PER_IP = 5;
    private static final int MAX_TRACKED_IPS = 4096;

    private final InstanceIdentity instanceIdentity;

    @Value("${carvigym.discovery.port:8089}")
    private int discoveryPort;

    @Value("${server.port:8080}")
    private int serverPort;

    private final ConcurrentHashMap<String, long[]> replyRateByIp = new ConcurrentHashMap<>();
    private volatile DatagramSocket socket;
    private volatile boolean stopping = false;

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
            byte[] reply = buildReplyPayload().getBytes(StandardCharsets.UTF_8);
            while (!stopping && !s.isClosed()) {
                DatagramPacket probe = new DatagramPacket(buffer, buffer.length);
                s.receive(probe);
                InetAddress source = probe.getAddress();
                if (!isAllowedLanAddress(source)) {
                    continue;
                }
                String text = new String(probe.getData(), 0, probe.getLength(), StandardCharsets.UTF_8).trim();
                if (PROBE.equals(text) && allowReply(source.getHostAddress())) {
                    try {
                        s.send(new DatagramPacket(reply, reply.length, source, probe.getPort()));
                    } catch (IOException sendEx) {
                        log.debug("No se pudo responder a sonda LAN {}: {}", source, sendEx.getMessage());
                    }
                }
            }
        } catch (SocketException e) {
            if (!stopping) {
                log.warn("Descubrimiento LAN no disponible en UDP {}: {}", discoveryPort, e.getMessage());
            }
        } catch (Exception e) {
            if (!stopping) {
                log.warn("Descubrimiento LAN detenido: {}", e.getMessage());
            }
        }
    }

    String buildReplyPayload() {
        return "CARVIGYM:" + serverPort + ":" + instanceIdentity.getInstanceId();
    }

    static boolean isAllowedLanAddress(InetAddress address) {
        if (address == null) return false;
        return address.isLoopbackAddress() || address.isSiteLocalAddress() || address.isLinkLocalAddress();
    }

    boolean allowReply(String ip) {
        long now = System.currentTimeMillis();
        if (replyRateByIp.size() >= MAX_TRACKED_IPS) {
            replyRateByIp.entrySet().removeIf(e -> now - e.getValue()[0] > 5000L);
            if (replyRateByIp.size() >= MAX_TRACKED_IPS) {
                replyRateByIp.clear();
            }
        }
        long[] state = replyRateByIp.computeIfAbsent(ip, k -> new long[]{now, 0L});
        synchronized (state) {
            if (now - state[0] >= 1000L) {
                state[0] = now;
                state[1] = 0L;
            }
            if (state[1] >= MAX_REPLIES_PER_SECOND_PER_IP) {
                return false;
            }
            state[1]++;
            return true;
        }
    }

    @PreDestroy
    public void stop() {
        stopping = true;
        DatagramSocket s = socket;
        if (s != null) s.close();
    }
}
