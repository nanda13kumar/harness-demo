# harness-demo: notes for Claude

- **Skills:** `.claude/skills/` holds project skills. Use the matching one before working in its area (Harness YAML, delegate/RBAC, images, access design, demo prep).
- **Continuous improvement:** at the end of every non-trivial task, follow `skill-upkeep`.
  - Add verified lessons to the relevant skill.
  - Correct guidance that turned out wrong.
  - Note the update in one line of the final report.
- **Public repo:** never commit secrets, tokens, the Harness account ID, or personal email addresses. Use placeholders.
- **Harness scope:** org `demo` holds the delegate, connectors, secrets, templates and groups (referenced with `org.`). Project `harness_demo` holds the pipeline, service, environment and infrastructure.
- **No Harness API access** from this machine (yet). Anything Harness-side is unverified until the user confirms it in the UI, so say so.
