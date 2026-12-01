package com.example.demo.controller;

import com.example.demo.api.HelloResponse;
import com.example.demo.config.AppProperties;
import com.example.demo.runtime.RuntimeInfo;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Demo endpoint. Reports what is running (app, version, OS, CPU architecture, pod)
 * and how it got there (Harness delegate scope/name, org, project, pipeline run),
 * so rollouts and the account- vs project-level delegate setups are easy to tell apart.
 */
@RestController
public class HelloController {

    private static final Logger log = LoggerFactory.getLogger(HelloController.class);

    private final AppProperties app;
    private final RuntimeInfo runtime;

    public HelloController(AppProperties app, RuntimeInfo runtime) {
        this.app = app;
        this.runtime = runtime;
    }

    @GetMapping("/")
    public HelloResponse hello() {
        AppProperties.Delegate delegate = app.delegate();
        AppProperties.Deployment deployment = app.deployment();

        log.info("GET / served app={} version={} delegateScope={} host={}",
                app.name(), app.version(), delegate.scope(), runtime.hostname());

        return new HelloResponse(
                message(),
                app.name(),
                app.version(),
                runtime.hostname(),
                runtime.os(),
                runtime.arch(),
                runtime.startedAt(),
                new HelloResponse.Delegate(delegate.scope(), delegate.name()),
                new HelloResponse.Deployment(deployment.harnessOrg(), deployment.harnessProject(),
                        deployment.pipeline(), deployment.executionId(), deployment.buildNumber()));
    }

    private String message() {
        return app.deployedByHarness()
                ? "Hello from %s, deployed by the %s-level Harness delegate '%s'"
                        .formatted(app.name(), app.delegate().scope(), app.delegate().name())
                : "Hello from %s (not deployed by Harness)".formatted(app.name());
    }
}
