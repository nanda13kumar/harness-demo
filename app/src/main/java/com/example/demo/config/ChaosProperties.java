package com.example.demo.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Switchable fault injection for resilience demos (canary verification, automatic rollback).
 * Both settings default to 0 = off, so a normal deployment is unaffected. Set through
 * the CHAOS_ERROR_RATE / CHAOS_LATENCY_MS environment variables (see application.properties).
 *
 * @param errorRate fraction of GET / requests answered with HTTP 500 (0.0 - 1.0)
 * @param latencyMs artificial delay added to every GET / request, in milliseconds
 */
@ConfigurationProperties(prefix = "app.chaos")
public record ChaosProperties(double errorRate, long latencyMs) {

    public boolean enabled() {
        return errorRate > 0 || latencyMs > 0;
    }
}
