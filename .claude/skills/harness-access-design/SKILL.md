---
name: harness-access-design
description: Design or review Harness platform structure and access control - account / org / project layout, user groups, custom roles, resource groups, role bindings, service accounts, delegate and connector placement - for least privilege, from this demo up to enterprise scale (hundreds of developers, a small DevOps team). Use for questions like "how should we structure Harness", "what access should developers get", or any change to docs/RBAC.md.
---

# Harness access and platform design

## Core model

- A **role binding** combines three things: a **principal** (user group or service account), a **role** (permissions) and a **resource group** (which resources). It's made **at a scope** (account, org or project).
- Resources and groups at a higher scope are inherited **downward** only.
- **Bind groups, never individual users.** Create groups at the highest scope where they'll need bindings. In this repo that's org `Org_A`, so the same group can be bound at org and project level.

## Placement heuristics

| Put at | What | Why |
|---|---|---|
| Account | Identity (SSO, SCIM), secret-manager connector, golden templates, OPA policies | One owner; shared by everyone |
| Org (business unit, or environment tier as here) | Delegates, cluster and cloud connectors, environments, BU templates | DevOps owns them; projects use them |
| Project (team or app) | Pipelines, services, project-specific secrets | Developers' area |

- **Delegates go by network zone and environment, not by project.** Per-project delegates sprawl, and production delegates never serve non-production work.
- **Developers *use* shared resources but never manage them:** **Access** without **Create/Edit**, and secrets get **Access only** (no View).
- **Environment type is the main control:** resource groups filter environments by Pre-Production or Production.
- **Approvals give separation of duties:** use `disallowPipelineExecutor: true`.
- **Pipelines change through Git pull requests** (Git Experience plus CODEOWNERS), so developers don't need pipeline Edit permission.
- **Remove the default "All … Users" viewer bindings,** but first confirm the admin has a direct Account Admin binding, so nobody gets locked out.

## This repo's concrete model

Today, on the free plan:
- Shared resources sit at account scope.
- Two pipelines contrast an account delegate with a project delegate.
- The approval uses `_project_all_users`.

The phase 2 design below needs a paid tier. See `docs/RBAC.md`, whose header lists what to adapt:
- **Roles:** `org_shared_consumer`, `org_platform_engineer`, `project_developer`
- **Resource groups:** `rg_org_shared`, `rg_project_preprod`
- **Groups:** `demo_developers`, `demo_tech_leads`, `demo_devops`
- **Service account:** `demo_automation`

Keep `docs/RBAC.md`, the pipeline's approval `userGroups`, and this skill consistent.

## Review checklist

- [ ] Every binding targets a group or service account, never a user
- [ ] No developer-facing role holds Create/Edit/Delete on connectors, secrets, delegates or environments, or any secret View
- [ ] Production environments are reachable only through roles that require an approval
- [ ] Service accounts have expiring tokens and an executor-level role, and can't approve
- [ ] DevOps can't manage users, roles or bindings (that's the account admin's job)
- [ ] There's a persona-by-action matrix showing what each role can and can't do, and it's been verified by logging in as each persona

## At scale

Manage organizations, projects, groups, roles, resource groups and role assignments with the Harness Terraform provider (`harness_platform_*`, follow `terraform-style-guide`). Onboarding a team should be one reviewed pull request that instantiates a module.

## Lessons learned

- 2026-12-07: On the Free plan, resource groups may be unavailable and custom roles are unclear, so least privilege has to come from: built-in roles, a dedicated approver user group named in the approval step, and **project boundaries** (developers hold no role in a production project). Service accounts (API tokens) stand in for extra users in demos; they cannot log in to the UI.

- 2026-12-01: For demos without real colleagues, Gmail plus addressing (`you+role@gmail.com`) gives distinct Harness users in one inbox. Those users need Username/Password login enabled, because Google SSO would sign them in as the base account. Trial plans may cap seats.
- 2026-12-01: Never write the user's real email address into this repo. It's public. Use `<you>+...` placeholders.
