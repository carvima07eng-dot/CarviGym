package com.carvigym.api.chat.websocket;

import com.carvigym.api.chat.service.ChatService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.messaging.MessagingException;
import org.springframework.messaging.handler.annotation.MessageExceptionHandler;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.messaging.handler.annotation.Payload;
import org.springframework.stereotype.Controller;

import java.security.Principal;
import java.util.Map;

@Slf4j
@Controller
@RequiredArgsConstructor
public class ChatWebSocketController {

    private final ChatService chatService;

    @MessageMapping("/chat.send")
    public void sendMessage(@Payload Map<String, Object> payload, Principal principal) {
        if (principal == null) {
            throw new MessagingException("No autenticado");
        }
        if (payload == null || payload.get("receiverId") == null || payload.get("content") == null) {
            throw new MessagingException("Faltan campos obligatorios en el mensaje");
        }
        Long senderId;
        Long receiverId;
        try {
            senderId = Long.parseLong(principal.getName());
            receiverId = Long.parseLong(payload.get("receiverId").toString());
        } catch (NumberFormatException e) {
            throw new MessagingException("Identificador de usuario inválido");
        }
        String content = payload.get("content").toString();
        chatService.sendMessage(senderId, receiverId, content);
    }

    @MessageExceptionHandler
    public void handleException(Exception ex) {
        log.warn("Error procesando mensaje STOMP: {}", ex.getMessage());
    }
}
