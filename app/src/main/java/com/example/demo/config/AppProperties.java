package com.example.demo.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Deployment metadata injected by the Harness pipeline as environment variables
 * (see application.properties for the env-var mapping and k8s/deployment.yaml).
 * Defaults ("none") mean the app was started outside a Harness deployment.
 *
 * @param name       application name, e.g. project-delegate-demo
 * @param version    APP_VERSION chosen at pipeline run time
 * @param delegate   which Harness delegate deployed this release
 * @param deployment which Harness org/project/pipeline/execution produced it
 */
@ConfigurationProperties(prefix = "app")
public record AppProperties(String name, String version, Delegate delegate, Deployment deployment) {

    /**
     * @param scope account | org | project (or none when not deployed by Harness)
     * @param name  delegate name as registered in Harness
     */
    public record Delegate(String scope, String name) {
    }

    public record Deployment(String harnessOrg, String harnessProject, String pipeline,
                             String executionId, String buildNumber) {
    }

    /** True when the delegate metadata was supplied, i.e. a Harness pipeline deployed us. */
    public boolean deployedByHarness() {
        return delegate != null && !"none".equals(delegate.scope());
    }
}
