# Harness platform RBAC matrix (deliverable 6)

**REFERENCE / TO BUILD.** Nothing here has been created in Harness. What can work on the Free plan is marked, and
everything that depends on a custom role or resource group is flagged **verify** because the docs are unclear
for Free (one Harness guide says Free accounts cannot create resource groups).

The demo has one human, so the personas are **service accounts**. Service accounts authenticate with `sat.` API
tokens and **cannot log in to the UI**: each persona is exercised through the API (`scripts/as-persona.sh`, TO BUILD).

## Model: principal x role x resource group x scope

A *role binding* grants a user group or service account a role (what it may do) on a resource group (which
resources), at a scope (account, org or project). Grant to **groups**, not individuals.

## Personas

| | Persona A: Developer | Persona B: SRE / Release Manager |
|---|---|---|
| Demo identities | service accounts `sa_dev_alice`, `sa_dev_bob` (team A), `sa_dev_carol` (team B) | service account `sa_release_manager` (and you, the admin, in the UI) |
| User group | `Developers` | `Release_Managers` (this is also the approver group named in the pipeline) |
| Dev / QA pipelines in own team scope | view + **execute** | view + execute |
| Production logs | **view** executions and logs | view |
| Execute a production deployment | **no**: the pipeline stops at the approval gate | yes (approve, then the canary runs) |
| Approve the production gate | **no**: not a `Release_Managers` member | **yes** (member of the approver group) |
| Trigger a manual rollback | no | yes (abort / rollback permission on the pipeline) |
| Override an active deployment freeze | **no** | **yes** (freeze override permission) |
| Edit pipeline or template | no (templates: access only) | no (platform engineers only) |
| Change concurrency tier / cap | **no**: fixed in the instance, and policy 4 rejects edits | no |
| Edit OPA policies | **no** | no (platform / security) |

## Mapping to Harness objects

| Capability | Role permission (resource: permission) | Resource group | Free plan? |
|---|---|---|---|
| Run own team's pipelines | Pipelines: View, **Execute**; Environments: View, Access; Services: View, Access; Templates: Access | project `All Project Level Resources` (built-in) | built-in roles: yes (`Pipeline Executor`) |
| Read production logs | Pipelines: View | same | yes |
| Block production execution for developers | no Execute on the production pipeline / project | needs a resource group filtered to Pre-Production environments **or a separate production project** where developers hold no role | resource group: **verify**; separate project: yes |
| Approve production | membership of the user group named in the approval step (`account.Release_Managers`) | n/a | yes. Whether a **service account** may approve through the API is **verify** (docs disagree); fallback: approve as yourself in the UI |
| Manual rollback | Pipelines: Execute (abort / rollback) | production project | yes |
| Override freeze windows | Deployment Freeze: Override (name as shown in the role editor) | account / org / project | custom role: **verify** |
| Edit OPA policies | Governance Policies: Edit (granted only to platform / security) | account | policy sets need a paid plan anyway |
| Create / read tokens | Service Accounts: Manage / View | account | yes (needs account admin) |

## Creating the demo identities (all free; run only when you decide to build)

```bash
source scripts/harness-api.sh
# one service account (repeat per persona); account scope shown
hapi POST "/ng/api/serviceaccount?accountIdentifier=$ACC" -H "Content-Type: application/json" \
  -d '{"identifier":"sa_dev_alice","name":"sa_dev_alice","email":"sa_dev_alice@example.invalid","description":"demo developer, team A"}'
# a token for it (value is returned once: pipe it into ~/.harness/personas/sa_dev_alice.token, mode 600, never print it)
#   POST /ng/api/apikey  (parentIdentifier=sa_dev_alice, apiKeyType=SERVICE_ACCOUNT)  then  POST /ng/api/token
# a user group containing it:  POST /ng/api/user-groups with "users":["<service account id>"] (UI: User Groups -> Add)
```

The exact request bodies are **unverified**; confirm in the API reference when creating them.

## Terraform (production shape, REFERENCE)

```hcl
# Needs the harness provider and a paid plan for custom roles / resource groups.
resource "harness_platform_usergroup" "release_managers" {
  identifier = "Release_Managers"
  name       = "Release_Managers"
  org_id     = var.org_id
  # externally_managed = true  -> membership comes from the identity provider (SCIM)
}

resource "harness_platform_resource_group" "prod_environments" {
  identifier          = "prod_environments"
  name                = "Production environments"
  org_id              = var.org_id
  allowed_scope_levels = ["project"]
  included_scopes { filter = "EXCLUDING_CHILD_SCOPES"  account_id = var.account_id  org_id = var.org_id  project_id = var.prod_project_id }
  resource_filter {
    include_all_resources = false
    resources {
      resource_type = "ENVIRONMENT"
      attribute_filter { attribute_name = "type"  attribute_values = ["Production"] }   # VERIFY attribute name
    }
  }
}

resource "harness_platform_roles" "developer" {
  identifier = "developer"
  name       = "Developer"
  org_id     = var.org_id
  permissions = ["core_pipeline_view", "core_pipeline_execute", "core_environment_view", "core_environment_access",
                 "core_service_view", "core_service_access", "core_template_access"]   # VERIFY identifiers in the role editor
  allowed_scope_levels = ["project"]
}

resource "harness_platform_role_assignments" "developers" {
  resource_group_identifier = "_all_project_level_resources"
  role_identifier           = harness_platform_roles.developer.identifier
  principal { identifier = "Developers"  type = "USER_GROUP" }
  org_id = var.org_id  project_id = var.dev_project_id
}
# ...plus a "release_manager" role (adds Execute on the production pipeline and Deployment Freeze: Override)
# bound to the Release_Managers group on the production project.
```

## What you can demonstrate on Free (plan to verify at test time)

1. `sa_dev_alice` runs team A's pipeline: allowed. `sa_dev_alice` tries to edit the template or approve: **403**.
2. `sa_dev_carol` (team B) cannot raise her pipeline's cap: the instance is fixed; policy 4 would also reject it.
3. The production gate stops a developer's run; you (a `Release_Managers` member) approve in the UI.
4. Optional, stronger: a second project `golden_prod` where `Developers` hold no role.
