package com.carvigym.api;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;

import java.nio.charset.StandardCharsets;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = {
        "carvigym.coach.key-file=target/no-coach-key.txt",
        "carvigym.billing.self-serve-tier-switching=false",
        "upload.dir=target/test-uploads"
})
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class BillingGateProductionModeIntegrationTest {

    @Autowired private MockMvc mvc;
    @Autowired private ObjectMapper json;

    @Test
    void productionBillingModeBlocksDirectEnterpriseCreationAndSelfServeUpgrade() throws Exception {
        String regResp = mvc.perform(post("/api/auth/register")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of(
                                "username", "prodowner",
                                "email", "prodowner@test.com",
                                "password", "Secret123!",
                                "displayName", "Prod Owner"))))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        String token = json.readTree(regResp).get("accessToken").asText();

        // Direct ENTERPRISE or PRO creation MUST be rejected with 400 when self-serve-tier-switching=false
        mvc.perform(post("/api/organizations")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of(
                                "name", "Free Enterprise Hack",
                                "orgType", "GYM",
                                "subscriptionTier", "ENTERPRISE"))))
                .andExpect(status().isBadRequest());

        // Creating without subscriptionTier defaults safely to STARTER
        String orgResp = mvc.perform(post("/api/organizations")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of(
                                "name", "Prod Starter Club",
                                "orgType", "GYM"))))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        JsonNode org = json.readTree(orgResp);
        assertThat(org.get("subscriptionTier").asText()).isEqualTo("STARTER");

        // Self-serve upgrade to PRO MUST also be blocked with 400
        mvc.perform(put("/api/organizations/" + org.get("id").asLong() + "/subscription")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of("subscriptionTier", "PRO"))))
                .andExpect(status().isBadRequest());
    }
}
