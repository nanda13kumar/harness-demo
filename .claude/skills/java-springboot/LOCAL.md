# Local notes for java-springboot (this repo)

Project-specific additions to the upstream skill, which is unedited (see ../README.md).

- **Image scans drive dependency decisions.** The Trivy gate (`fail_on_severity: critical`) reports vulnerable transitive libraries (Tomcat, Spring Framework, Jackson) from the Boot BOM. The upstream rule still holds: **never upgrade Spring Boot or dependencies implicitly.** Present the options and let the user decide.
- **Check that a "fixed version" exists before pinning it.** Scanner advice listed Tomcat `10.1.58`, which was never published; the newest 10.1.x on Maven Central was `10.1.62`. Query `https://repo1.maven.org/maven2/<group path>/<artifact>/maven-metadata.xml` first.
- **Boot BOM overrides** are properties in the `pom.xml` `<properties>` block (for example `<tomcat.version>`), and need no dependency edits.
- **Test an upgrade in a scratch copy first** (copy `app/` to the scratchpad, bump, run `mvn package` in Docker, scan the jar with `aquasec/trivy rootfs --severity CRITICAL app.jar`), then report findings before touching the repo.
- **Applied 2026-12-02:** Boot 3.5.7 → 3.5.16 plus `tomcat.version=10.1.62` and `jackson-bom.version=2.21.9` (comments in `pom.xml`). Result: 6/6 tests, CRITICAL 9 → 2, HIGH → 0. The 2 left are in `.trivyignore` with an expiry; the Boot 4 migration retires them and the pins.
- **Some CVEs are only fixed in the next major line.** For example, `spring-webmvc` 6.2.x findings were listed as fixed only in Spring Framework 7 (Boot 4).
