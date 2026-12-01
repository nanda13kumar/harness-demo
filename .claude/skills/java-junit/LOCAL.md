# Local notes for java-junit (this repo)

Project-specific additions to the upstream skill, which is unedited (see ../README.md).

- **CI environment leaks into Spring tests.** Harness CI Run steps export pipeline variables (for example `app_name`, `app_version`) as environment variables, and Spring Boot's relaxed binding maps `app_name` onto `app.name`.
  - Any `@SpringBootTest` that asserts a property-driven value must pin that property in `@SpringBootTest(properties = …)`, which outranks environment variables.
  - This is the upstream "determinism" rule applied to the environment.
- **Reproduce CI conditions before declaring a fix:**
  `docker run --rm -v "$PWD":/src -w /src -e app_name=x -e app_version=v9 maven:3.9.11-eclipse-temurin-21 mvn -B test`
  Then do a red check: the old test must fail under the same variables.
