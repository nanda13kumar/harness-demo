# Access control: least privilege for the `Org_A` org (phase 2)

> **Status: deferred until a paid license is available.** Custom roles, resource groups and multiple user groups depend on the Harness tier. The current setup (two pipelines, account-level and project-level delegates) runs on the free plan without this.
>
> When you get to this, three things need adapting:
> - **Shared connectors, secrets and templates now live at account scope.** So `rg_org_shared` and `org_shared_consumer` should target account resources, through an account-level resource group and role.
> - **The project pipeline's Approval stage currently uses `_project_all_users`** with `disallowPipelineExecutor: false`. Switch it to `org.demo_tech_leads` with `true`.
> - **The delegate in the demo project is now project-level** (`harness-demo-project-delegate`), not an org-level `demo-dev-delegate`. DevOps manages it through a project binding, or the org binding that includes child scopes.

This sets up a small version of an enterprise team, scoped to org `Org_A` and project `demo_java_build`:

| Persona | How many | Principal |
|---|---|---|
| Developer | 10 | users in group `demo_developers` |
| Tech lead / approver | 1 | user in group `demo_tech_leads` |
| DevOps engineer | 1 | user in group `demo_devops` |
| Automation | 1 | service account `demo_automation` |

## How Harness access control works

Access is granted by a **role binding**, which has three parts:
- **who:** a user group or service account
- **can do what:** a role, which is a set of permissions
- **on which resources:** a resource group

Each binding is made at a **scope** (account, org or project). The rules followed here:
- **Grant to groups, never to individual users.** Onboarding someone then means adding them to a group.
- **Create the groups and the service account at org scope,** so they can be bound both at the org (for shared connectors) and in the project (for pipelines).
- **No built-in admin roles for developers.** Custom roles grant only what each persona needs.
- **Developers *use* shared resources, they never *see or manage* them.** The connector and secret **Access** permission lets a pipeline use them at run time. **View** and **Create/Edit** are withheld.

## The target model

```text
Org "Org_A"
  ├── shared resources (owned by DevOps): connectors, secrets, templates, delegate
  │     demo_devops                     → org_platform_engineer  @ All resources incl. child scopes
  │     demo_developers, demo_tech_leads,
  │     demo_automation                 → org_shared_consumer    @ rg_org_shared
  └── Project "demo_java_build" (pipeline, service, environment dev [PreProduction], infra)
        demo_developers, demo_tech_leads → project_developer      @ rg_project_preprod
        demo_automation                  → Pipeline Executor      @ rg_project_preprod
        demo_tech_leads                  → named approver in the pipeline's Approval stage
```

---

## Step 1: Make sure users can log in with a password

Test users share your inbox through Gmail **plus addressing**. For example, `<you>+demo-dev01@gmail.com` delivers to `<you>@gmail.com`, but Harness treats it as a separate user.

Those users can't sign in with Google, because Google would log them in as you. So they need password login:
- **Account Settings → Authentication:** check that **Username/Password** login is enabled alongside Google.

Free and trial plans can cap the number of users. If you hit the cap, use 2–3 developers instead of 10; the model is the same.

## Step 2: Org resource groups

**Org Settings (demo) → Access Control → Resource Groups → + New Resource Group**

### `rg_org_shared`: what developers may *use* at org level

| Setting | Value |
|---|---|
| Resource scope | **Organization only** (not "including projects") |
| Resources | **Connectors:** All. **Secrets:** All. **Templates:** All. |
| Not included | Delegates, user groups, service accounts, everything else |

DevOps uses the built-in **All Resources Including Child Scopes** at org level, so no group needs creating for them.

## Step 3: Org roles

**Org Settings (demo) → Access Control → Roles → + New Role**

### `org_shared_consumer`: developers, tech lead, automation

Tick **only** these:

| Resource | Permissions |
|---|---|
| Connectors | View, Access |
| Secrets | **Access only.** Developers can't list or read secrets, but pipelines can use them. |
| Templates | View, Access |

### `org_platform_engineer`: DevOps

| Resource | Permissions |
|---|---|
| Delegates (and delegate configurations) | View, Create/Edit, Delete |
| Connectors, Secrets | View, Create/Edit, Delete, Access |
| Templates | View, Create/Edit, Delete, Access |
| Services, Environments (incl. infrastructure) | View, Create/Edit, Delete, Access |
| Pipelines | View, Create/Edit, Execute |
| Projects | View |
| **Not granted** | Users, user groups, roles, resource groups, service accounts, org settings, creating or deleting projects |

DevOps runs the platform but doesn't manage people or permissions. That stays with the account admin, which is you.

## Step 4: Org user groups and users

**Org Settings (demo) → Access Control → User Groups → + New User Group**

| User group | Members |
|---|---|
| `demo_developers` | `<you>+demo-dev01@gmail.com` … `<you>+demo-dev10@gmail.com` |
| `demo_tech_leads` | `<you>+demo-lead@gmail.com` |
| `demo_devops` | `<you>+demo-devops@gmail.com` |

Use the identifiers exactly as shown. The pipeline's Approval stage refers to `org.demo_tech_leads`.

To create the users: **Org Settings (demo) → Access Control → Users → + New User.**
- Enter the emails and select the user group in the same dialog. **Don't pick a role there.** Roles come from the groups.
- Each address gets an invite email. Accept it and set a password.
- Tip: use a separate Chrome profile or incognito window for each persona.

## Step 5: Org role bindings

**Org Settings (demo) → Access Control → User Groups →** *(group)* **→ Manage Roles**

| User group | Role | Resource group |
|---|---|---|
| `demo_devops` | `org_platform_engineer` | All Resources Including Child Scopes |
| `demo_developers` | `org_shared_consumer` | `rg_org_shared` |
| `demo_tech_leads` | `org_shared_consumer` | `rg_org_shared` |

## Step 6: Project resource group, role and bindings

All inside **project harness-demo → Project Settings → Access Control**.

### Resource group `rg_project_preprod`

| Setting | Value |
|---|---|
| Resource scope | Project only |
| Pipelines | All |
| Services | All |
| Environments | **By type: Pre-Production** |

The environment filter is the main control. If you later add a `prod` environment (type Production), nobody bound to this group can deploy to it.

### Role `project_developer`

| Resource | Permissions |
|---|---|
| Pipelines | **View, Execute.** No Create/Edit: pipeline changes go through Git pull requests on `.harness/`. |
| Services | View, Access |
| Environments | View, Access |
| **Not granted** | Pipeline edit or delete, connectors, secrets, delegates, variables, anything administrative |

### Bindings

**Project Settings → Access Control → User Groups.** Org groups appear here as inherited groups. **Manage Roles** on each:

| User group | Role | Resource group |
|---|---|---|
| `demo_developers` | `project_developer` | `rg_project_preprod` |
| `demo_tech_leads` | `project_developer` | `rg_project_preprod` |

The tech lead's role is the same as the developers'. Their extra power comes only from being the **named approver** in the pipeline's Approval stage. The approval is set with `disallowPipelineExecutor: true`, so nobody can approve a deployment they started themselves.

`demo_devops` needs no project binding. Its org binding already covers child scopes.

## Step 7: Service account for automation

**Org Settings (demo) → Access Control → Service Accounts → + New Service Account:** `demo_automation`

Role bindings:
- **Org:** `org_shared_consumer` on `rg_org_shared`
- **Project** (Project Settings → Access Control → Service Accounts, or its role bindings): built-in **Pipeline Executor** on `rg_project_preprod`

If the project screen doesn't offer org-level service accounts, there's another way. Bind it at org scope to Pipeline Executor, on an org resource group limited to project `demo_java_build`, with Pipelines, Services and Environments (Pre-Production) selected.

Then **API Keys → + API Key → + Token**, with an expiry of 30 days or less. Store the token in a password manager. It's shown only once.

What the service account can do: start the pipeline, for example from another CI system or a script. What it can't do: approve deployments, edit pipelines, or read secrets.

```bash
# Start the pipeline as the service account. Check the endpoint against the Harness API docs ("Execute a Pipeline").
curl -sS -X POST \
  "https://app.harness.io/gateway/pipeline/api/pipeline/execute/demo_service_ci_cd?accountIdentifier=$HARNESS_ACCOUNT_ID&orgIdentifier=Org_A&projectIdentifier=demo_java_build&branch=main" \
  -H "x-api-key: $HARNESS_SA_TOKEN" -H "Content-Type: application/yaml" \
  --data-binary @- <<'EOF'
pipeline:
  identifier: demo_service_ci_cd
  properties:
    ci:
      codebase:
        build:
          type: branch
          spec:
            branch: main
  variables:
    - name: os_variant
      type: String
      value: ubuntu
    - name: app_version
      type: String
      value: v1
EOF
```

## Step 8: Remove broad default access

Harness has built-in "all users" groups that can quietly grant viewer access to everyone:
- **Project Settings → Access Control → User Groups → All Project Users**
- **Org Settings → Access Control → User Groups → All Organization Users**
- **Account Settings → Access Control → User Groups → All Account Users**

If any of these has a role binding such as *Project Viewer*, *Organization Viewer* or *Account Viewer*, remove it. Otherwise every developer can browse connectors, secret names and other projects.

Before removing the account-level one, **check that your own user has Account Admin directly** (Account Settings → Access Control → Users → you), so you don't lock yourself out.

## Step 9: Verify, and capture screenshots for the lab notes

Log in as each persona and check:

| Action | Developer | Tech lead | DevOps | Service account |
|---|---|---|---|---|
| See and run `demo-service-ci-cd` | ✅ | ✅ | ✅ | ✅ (API) |
| Edit or delete the pipeline in the UI | ❌ | ❌ | ✅ edit / ❌ delete | ❌ |
| Approve a deployment | ❌ | ✅ (not their own run) | ❌ | ❌ |
| View the list of secrets | ❌ | ❌ | ✅ | ❌ |
| Create or edit a connector | ❌ | ❌ | ✅ | ❌ |
| See or manage the delegate | ❌ | ❌ | ✅ | ❌ |
| Invite users or change roles | ❌ | ❌ | ❌ | ❌ |
| Deploy to a Production environment (if you add one) | ❌ | ❌ | ✅ | ❌ |

The best test for the demo: a developer starts the pipeline, the run stops at **Approve Deployment**, the developer can't approve it, and the tech lead approves it from another browser profile.

## Managing this as code (next step)

Everything in this guide can be defined with the Harness Terraform provider: `harness_platform_organization`, `harness_platform_project`, `harness_platform_usergroup`, `harness_platform_roles`, `harness_platform_resource_group`, `harness_platform_role_assignments` and `harness_platform_service_account`. Then onboarding a new team becomes one reviewed pull request.
