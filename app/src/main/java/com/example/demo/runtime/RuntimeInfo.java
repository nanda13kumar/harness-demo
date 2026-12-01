package com.example.demo.runtime;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.lang.management.ManagementFactory;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;

/**
 * Facts about the container this instance runs in, resolved once at startup:
 * pod hostname, base OS (from /etc/os-release), CPU architecture and start time.
 */
@Component
public class RuntimeInfo {

    private static final Logger log = LoggerFactory.getLogger(RuntimeInfo.class);

    private final String hostname = resolveHostname();
    private final String os = resolveOsName(Path.of("/etc/os-release"));
    private final String arch = System.getProperty("os.arch");
    // JVM start time == pod start time for this single-process container
    private final Instant startedAt = Instant.ofEpochMilli(ManagementFactory.getRuntimeMXBean().getStartTime());

    public String hostname() {
        return hostname;
    }

    public String os() {
        return os;
    }

    public String arch() {
        return arch;
    }

    public Instant startedAt() {
        return startedAt;
    }

    /** In Kubernetes the hostname is the pod name, so it shows which pod answered. */
    private static String resolveHostname() {
        try {
            return InetAddress.getLocalHost().getHostName();
        } catch (UnknownHostException e) {
            log.warn("Could not resolve hostname: {}", e.getMessage());
            return "unknown";
        }
    }

    /**
     * Reads PRETTY_NAME from an os-release file (e.g. "CentOS Stream 9").
     * Falls back to the JVM's os.name when the file is absent (e.g. on macOS).
     */
    static String resolveOsName(Path osRelease) {
        try {
            return Files.readAllLines(osRelease).stream()
                    .filter(line -> line.startsWith("PRETTY_NAME="))
                    .map(line -> line.substring("PRETTY_NAME=".length()).replace("\"", ""))
                    .findFirst()
                    .orElse(System.getProperty("os.name"));
        } catch (IOException e) {
            return System.getProperty("os.name");
        }
    }
}
