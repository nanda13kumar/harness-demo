package com.example.demo.api;

import java.time.Instant;

/**
 * Body of GET /. A record, so JSON field order is stable (declaration order).
 */
public record HelloResponse(
        String message,
        String app,
        String version,
        String hostname,
        String os,
        String arch,
        Instant startedAt,
        Delegate delegate,
        Deployment deployment) {

    /** Which Harness delegate deployed this release. */
    public record Delegate(String scope, String name) {
    }

    /** Which Harness org / project / pipeline run produced this release. */
    public record Deployment(String harnessOrg, String harnessProject, String pipeline,
                             String executionId, String buildNumber) {
    }
}
