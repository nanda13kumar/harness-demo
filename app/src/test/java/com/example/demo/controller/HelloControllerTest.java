package com.example.demo.controller;

import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.web.servlet.MockMvc;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

class HelloControllerTest {

    /**
     * Started without Harness metadata, e.g. `docker run` on a laptop.
     * The defaults are pinned explicitly: test properties outrank environment variables,
     * so the test stays deterministic even where the CI step exports variables such as
     * app_name (Harness CI does, and Spring binds app_name onto app.name).
     */
    @Nested
    @SpringBootTest(properties = {
            "app.name=demo-service",
            "app.version=v1",
            "app.delegate.scope=none",
            "app.delegate.name=none",
            "app.deployment.pipeline=none"})
    @AutoConfigureMockMvc
    class WithoutHarnessMetadata {

        @Autowired
        private MockMvc mvc;

        @Test
        void helloReportsRuntimeAndNoDelegate() throws Exception {
            mvc.perform(get("/"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.message").value("Hello from demo-service (not deployed by Harness)"))
                    .andExpect(jsonPath("$.app").value("demo-service"))
                    .andExpect(jsonPath("$.version").value("v1"))
                    .andExpect(jsonPath("$.arch").exists())
                    .andExpect(jsonPath("$.os").exists())
                    .andExpect(jsonPath("$.startedAt").isString())
                    .andExpect(jsonPath("$.delegate.scope").value("none"))
                    .andExpect(jsonPath("$.deployment.pipeline").value("none"));
        }

        @Test
        void livenessProbeIsUp() throws Exception {
            mvc.perform(get("/actuator/health/liveness"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.status").value("UP"));
        }

        @Test
        void readinessProbeIsUp() throws Exception {
            mvc.perform(get("/actuator/health/readiness"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.status").value("UP"));
        }
    }

    /** Values a Harness pipeline injects through k8s/deployment.yaml. */
    @Nested
    @SpringBootTest(properties = {
            "app.name=project-delegate-demo",
            "app.version=v2",
            "app.delegate.scope=project",
            "app.delegate.name=harness-demo-project-delegate",
            "app.deployment.harness-org=demo",
            "app.deployment.harness-project=harness_demo",
            "app.deployment.pipeline=project_delegate_demo",
            "app.deployment.execution-id=abc123",
            "app.deployment.build-number=7"})
    @AutoConfigureMockMvc
    class WithHarnessMetadata {

        @Autowired
        private MockMvc mvc;

        @Test
        void helloReportsDelegateAndDeployment() throws Exception {
            mvc.perform(get("/"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.message").value(
                            "Hello from project-delegate-demo, deployed by the project-level Harness delegate 'harness-demo-project-delegate'"))
                    .andExpect(jsonPath("$.version").value("v2"))
                    .andExpect(jsonPath("$.delegate.scope").value("project"))
                    .andExpect(jsonPath("$.delegate.name").value("harness-demo-project-delegate"))
                    .andExpect(jsonPath("$.deployment.harnessOrg").value("demo"))
                    .andExpect(jsonPath("$.deployment.harnessProject").value("harness_demo"))
                    .andExpect(jsonPath("$.deployment.buildNumber").value("7"));
        }
    }
}
