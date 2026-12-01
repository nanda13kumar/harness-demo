package com.example.demo.runtime;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.file.Files;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertEquals;

class RuntimeInfoTest {

    @Test
    void resolveOsNameReadsPrettyName(@TempDir Path dir) throws Exception {
        Path osRelease = dir.resolve("os-release");
        Files.writeString(osRelease, "NAME=\"CentOS Stream\"\nPRETTY_NAME=\"CentOS Stream 9\"\n");
        assertEquals("CentOS Stream 9", RuntimeInfo.resolveOsName(osRelease));
    }

    @Test
    void resolveOsNameFallsBackWhenFileMissing(@TempDir Path dir) {
        assertEquals(System.getProperty("os.name"), RuntimeInfo.resolveOsName(dir.resolve("missing")));
    }
}
