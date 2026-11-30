package com.example.demo.controller;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.io.IOException;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;

/**
 * Demo endpoint. Returns the app version (from APP_VERSION) plus host, base OS
 * and CPU architecture, which makes rollouts and multi-arch/multi-OS images easy to see.
 */
@RestController
public class HelloController {

    private static final Logger log = LoggerFactory.getLogger(HelloController.class);

    private final String version;
    private final String hostname;
    private final String os;
    private final String arch = System.getProperty("os.arch");

    public HelloController(@Value("${app.version}") String version) {
        this.version = version;
        this.hostname = resolveHostname();
        this.os = resolveOsName(Path.of("/etc/os-release"));
    }

    @GetMapping("/")
    public Map<String, String> hello() {
        log.info("GET / served version={} host={} os={} arch={}", version, hostname, os, arch);
        return Map.of(
                "message", "Hello from demo-service",
                "version", version,
                "hostname", hostname,
                "os", os,
                "arch", arch);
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
