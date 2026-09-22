package com.carvigym.api.chat.websocket;

import com.carvigym.api.chat.dto.ChatMessageDTO;
import com.carvigym.api.chat.service.ChatService;
import lombok.RequiredArgsConstructor;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.messaging.handler.annotation.Payload;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Controller;

import java.util.Map;

@Controller
@RequiredArgsConstructor
public class ChatWebSocketController {

    private final ChatService chatService;
    private final SimpMessagingTemplate messagingTemplate;

    @MessageMapping("/chat.send")
    public void sendMessage(@Payload Map<String, Object> payload) {
        Long senderId = Long.parseLong(payload.get("senderId").toString());
        Long receiverId = Long.parseLong(payload.get("receiverId").toString());
        String content = payload.get("content").toString();

        ChatMessageDTO message = chatService.sendMessage(senderId, receiverId, content);
        messagingTemplate.convertAndSendToUser(receiverId.toString(), "/queue/messages", message);
        messagingTemplate.convertAndSendToUser(senderId.toString(), "/queue/messages", message);
    }
}
