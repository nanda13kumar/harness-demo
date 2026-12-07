package com.example.demo.chaos;

import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.web.servlet.MockMvc;

import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** Properties are pinned in each case so the result never depends on the CI environment. */
class ChaosFilterTest {

    @Nested
    @SpringBootTest(properties = {"app.chaos.error-rate=0", "app.chaos.latency-ms=0"})
    @AutoConfigureMockMvc
    class Disabled {
        @Autowired
        private MockMvc mvc;

        @Test
        void trafficIsUntouchedByDefault() throws Exception {
            mvc.perform(get("/")).andExpect(status().isOk());
        }
    }

    @Nested
    @SpringBootTest(properties = {"app.chaos.error-rate=1.0", "app.chaos.latency-ms=0"})
    @AutoConfigureMockMvc
    class AllErrors {
        @Autowired
        private MockMvc mvc;

        @Test
        void appRequestsFailWithHttp500() throws Exception {
            mvc.perform(get("/")).andExpect(status().isInternalServerError());
        }

        @Test
        void healthProbesStayUpSoThePodKeepsReceivingTraffic() throws Exception {
            mvc.perform(get("/actuator/health/readiness")).andExpect(status().isOk());
            mvc.perform(get("/actuator/health/liveness")).andExpect(status().isOk());
        }
    }

    @Nested
    @SpringBootTest(properties = {"app.chaos.error-rate=0", "app.chaos.latency-ms=300"})
    @AutoConfigureMockMvc
    class Latency {
        @Autowired
        private MockMvc mvc;

        @Test
        void appRequestsAreDelayed() throws Exception {
            long start = System.nanoTime();
            mvc.perform(get("/")).andExpect(status().isOk());
            long elapsedMs = (System.nanoTime() - start) / 1_000_000;
            assertTrue(elapsedMs >= 300, "expected at least 300 ms, was " + elapsedMs);
        }
    }
}
