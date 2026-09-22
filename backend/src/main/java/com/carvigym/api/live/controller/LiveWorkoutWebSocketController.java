package com.carvigym.api.live.controller;

import com.carvigym.api.live.dto.LiveUpdateDTO;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.messaging.handler.annotation.SendTo;
import org.springframework.stereotype.Controller;

@Controller
public class LiveWorkoutWebSocketController {

    @MessageMapping("/live.update")
    @SendTo("/topic/live")
    public LiveUpdateDTO handleLiveUpdate(LiveUpdateDTO update) {
        return update;
    }
}
