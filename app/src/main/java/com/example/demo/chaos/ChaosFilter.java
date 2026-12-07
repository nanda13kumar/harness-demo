package com.example.demo.chaos;

import com.example.demo.config.ChaosProperties;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.concurrent.ThreadLocalRandom;

/**
 * Injects synthetic latency and HTTP 500s into application traffic when enabled.
 *
 * <p>Health endpoints (/actuator/**) are deliberately excluded: the pods must stay Ready so
 * Kubernetes keeps routing traffic to the faulty canary and the deployment verification step
 * (not the readiness probe) is what detects the problem, exactly like a real bad release.
 */
@Component
public class ChaosFilter extends OncePerRequestFilter {

    private static final Logger log = LoggerFactory.getLogger(ChaosFilter.class);

    private final ChaosProperties chaos;

    public ChaosFilter(ChaosProperties chaos) {
        this.chaos = chaos;
        if (chaos.enabled()) {
            log.warn("CHAOS ENABLED: errorRate={} latencyMs={} (synthetic faults on GET /)",
                    chaos.errorRate(), chaos.latencyMs());
        }
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        return !chaos.enabled() || request.getRequestURI().startsWith("/actuator");
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response,
                                    FilterChain chain) throws ServletException, IOException {
        if (chaos.latencyMs() > 0) {
            try {
                Thread.sleep(chaos.latencyMs());
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }
        if (chaos.errorRate() > 0 && ThreadLocalRandom.current().nextDouble() < chaos.errorRate()) {
            response.sendError(HttpServletResponse.SC_INTERNAL_SERVER_ERROR, "synthetic fault injected");
            return;
        }
        chain.doFilter(request, response);
    }
}
