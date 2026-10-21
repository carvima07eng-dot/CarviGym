package com.carvigym.api.coach;

/** The AI coach cannot answer right now: no API key, provider error or free-tier limit. */
public class CoachUnavailableException extends RuntimeException {
    public CoachUnavailableException(String message) {
        super(message);
    }
}
