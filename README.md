# devicebasedauth.org Actions

GitHub Actions for [devicebasedauth.org](https://devicebasedauth.org) (DBA). Pin them by commit
SHA, not by tag.

## One-time owner setup

Create a workload trust policy from a DBA CLI profile allowed to request trust policy changes.
Use a CLI build that shows `dba workload policies add` in its help. If your installed CLI lacks
that command, run `node packages/cli/dba.js` from a current [DBA source checkout](https://github.com/curtcox/device-based-auth).

Save a policy such as this one as `policy.json`. Use your repository's numeric ID and its owner's
numeric ID as strings. For example, get them with
`gh api repos/OWNER/REPO --jq '[.id, .owner.id]'`. This policy permits publishing to one SubEtha
topic from the repository's main branch.

```json
{
  "kind": "github",
  "name": "Publish build alerts",
  "match": {
    "repository_id": "123456789",
    "repository_owner_id": "12345678",
    "ref": ["refs/heads/main"]
  },
  "aud": ["subetha.us"],
  "grants": [{
    "actions": ["subetha:publish"],
    "resources": ["@me/build-alerts"],
    "limits": { "spend_usd_per_month": 1 }
  }],
  "token_lifetime_s": 900
}
```

```sh
dba workload policies add --file policy.json
dba workload policies list
```

The owner approves the proposed policy at DBA. Use its `wtp_…` ID as the action's `policy` input.
The same operations are available through DBA MCP as `add_trust_policy` and
`list_trust_policies`.

The policy owner's DBA account must also be linked once on each site an action calls:

| Action | Account link |
|---|---|
| `cronly-job` | [Cronly terminal setup](https://github.com/curtcox/cronly/blob/main/docs/devicebasedauth.md#set-up-an-account-from-a-terminal) |
| `hashbin-publish` | [HashBin terminal setup](https://github.com/curtcox/hashbin.org/blob/main/docs/devicebasedauth.md#set-up-an-account-from-the-terminal) |
| `subetha-notify` | [SubEtha terminal setup](https://subetha.us/docs/devices.html#enrolling-a-device), using `subetha dba link` |

Complete the owner approval at DBA before running the workflow. If a site has yet to deploy
its terminal path, use its signed-in account link page.

## `setup-dba`

Gets the job a short-lived DBA **workload credential** with no stored secret. The job's own GitHub
OIDC token is exchanged under a **trust policy** that the account owner created. The policy
matches the repository by id, and optionally the ref, workflow and environment. The credential is
bound to a key made in the runner, which never leaves it and is deleted with the job. Later steps
use `dba` as on any device.

```yaml
permissions:
  id-token: write   # lets the job ask GitHub for its OIDC token
  contents: read

steps:
  - uses: curtcox/dba-actions/setup-dba@<commit sha>
    with:
      policy: wtp_0123456789ABCDEF
  - run: dba curl -sS -X POST --data-binary @dist/site.tar https://hashbin.org/api/content
  - run: dba token --aud cronly.org   # a 10-minute bearer token for plain curl
```

The bearer form needs a policy created with `bearer_allowed: true`. Use it for a step that can't
run `dba`: it gives a five-minute token for one site, and no key or credential is kept.

```yaml
  - id: dba
    uses: curtcox/dba-actions/setup-dba@<commit sha>
    with:
      policy: wtp_0123456789ABCDEF
      bearer: true
      audience: subetha.us
  - run: curl -sS -H "Authorization: Bearer ${{ steps.dba.outputs.token }}" https://subetha.us/v1/...
```

| Input | Default | |
|-------|---------|---|
| `policy` | (required) | The trust policy ID (`wtp_…`) from [owner setup](#one-time-owner-setup) or `dba workload policies list`. |
| `origin` | `https://devicebasedauth.org` | The DBA server. |
| `lifetime` | the policy's | Seconds, 300–3600, at most the policy's. |
| `bearer` | `false` | `true` for the bearer form. |
| `audience` | | With `bearer`, the site (needed when the policy names several). |
| `dba-ref` | pinned per release | The DBA commit the `dba` CLI is installed from. |

Outputs: `cid` (the credential id), `expires-at` (Unix seconds) and `token` (bearer form only,
masked in logs). Each run writes a job summary saying what was issued and what it cost. The policy
owner's DBA balance pays, at the `workload_exchange` price.

What the exchange refuses: other repositories (matched by id, so a renamed or transferred
repository never matches), refs or workflows the policy does not list, pull requests from forks
(unless the policy allows them read-only), a token used twice, a deleted policy and an empty
balance. Deleting the policy ends its bearer tokens. A workload credential ends at its expiry and
is never renewed.

`setup-dba` installs the CLI from the pinned `dba-ref` commit of [curtcox/device-based-auth](https://github.com/curtcox/device-based-auth). The
CLI has no dependencies other than the zero-dependency verifier. The design is in that repository
at `todo/github_integration.md` §7 and `todo/vendor_integrations.md` (VX5).

## `hashbin-publish`

Publishes a file to [HashBin](https://hashbin.org) with the workload credential from `setup-dba`,
then attaches devicebasedauth.org's signed **provenance statement** that this run made it. DBA
takes the source (repository and its id, commit, ref, workflow and run id) from the credential's
verified GitHub claims, never from the job; HashBin checks the statement against the stored bytes
and shows it on the content page ("Built by GitHub Actions in sample-org/site at a94a8fe").

```yaml
permissions:
  id-token: write
  contents: read

steps:
  - uses: curtcox/dba-actions/setup-dba@<commit sha>
    with:
      policy: wtp_0123456789ABCDEF   # with hashbin.org among its audiences and hashbin:content:write
  - id: publish
    uses: curtcox/dba-actions/hashbin-publish@<commit sha>
    with:
      path: dist/report.html
      content-type: text/html
  - run: echo "Published at ${{ steps.publish.outputs.url }}"
```

| Input | Default | |
|-------|---------|---|
| `path` | (required) | The file. |
| `content-type` | `application/octet-stream` | Its media type. |
| `retention-months` | `1` | Prepaid retention, 1–120. |
| `provenance` | `true` | `false` to publish without a statement. Files of 64 bytes or less are held in their id and get none. |
| `hashbin-origin`, `dba-origin` | production | The servers. |

| Output | |
|--------|---|
| `cid` | The content id. |
| `url` | The content page, `https://hashbin.org/info/<cid>`: what to give people. It shows the provenance. |
| `raw-url` | The bytes themselves, `https://256t.us/<cid>`: what to give a program. HashBin supplies it, so another server names its own. |
| `provenance` | The statement's `prv_…` id, or empty. |

Costs: HashBin's retention price and 1 cent for the statement from the HashBin account the policy
owner linked, and DBA's `provenance_sign` from the policy owner's DBA balance.

## `cronly-job`

Runs, saves, pauses or resumes a [cronly](https://cronly.org) job with the workload credential from
`setup-dba`. cronly checks the credential's grant for `cronly.org` (`cronly:run` to run,
`cronly:change` to save, pause or resume, on `job:<name>`; saving also needs `action:<its action>`)
and charges the cronly account the policy owner linked.

```yaml
steps:
  - uses: curtcox/dba-actions/setup-dba@<commit sha>
    with:
      policy: wtp_0123456789ABCDEF   # with cronly.org among its audiences and cronly:run on job:deploy-*
  - id: cronly
    uses: curtcox/dba-actions/cronly-job@<commit sha>
    with:
      job: deploy-site
      input: '{"sha":"${{ github.sha }}"}'
  - run: echo "cronly run ${{ steps.cronly.outputs.run-id }}"
```

| Input | Default | |
|-------|---------|---|
| `job` | (required) | The job's name. |
| `operation` | `run` | `run`, `save`, `pause` or `resume`. |
| `input` | `{}` | For `run`, a JSON object of strings: the run's `{{input.*}}`. |
| `action`, `cron` | | For `save`, the saved action the job calls and its schedule (empty: runs only when triggered). |
| `idempotency-key` | run, attempt and job | Makes a repeated step safe: cronly runs a job once per key. |
| `dry-run` | `false` | `true` for cronly's price only. |
| `cronly-origin` | production | The server. |

Outputs: `run-id` and `status` (for `run`), and `microdollars`: what cronly reserved for the run,
charged for the change, or quoted.

## `subetha-notify`

Publishes a notification to a [SubEtha](https://subetha.us) topic with the workload credential
from `setup-dba`. SubEtha checks the credential's `subetha:publish` grant for the topic and charges
the SubEtha account the policy owner linked; `@me` is that account's handle.

```yaml
steps:
  - uses: curtcox/dba-actions/setup-dba@<commit sha>
    with:
      policy: wtp_0123456789ABCDEF   # with subetha.us among its audiences and subetha:publish on @me/builds
  - if: failure()
    uses: curtcox/dba-actions/subetha-notify@<commit sha>
    with:
      topic: '@me/builds'
      title: ${{ github.repository }}
      message: Build ${{ github.run_number }} failed on ${{ github.ref_name }}
      priority: high
      tags: warning
```

| Input | Default | |
|-------|---------|---|
| `topic` | (required) | `@me/<name>` or `@handle/<name>`. |
| `message` | (required) | Up to 4 KiB. |
| `title`, `priority`, `tags` | | Priority `1`–`5` or `min`…`max`; tags comma-separated. |
| `click` | this workflow run | An `https` URL opened when the notification is tapped. |
| `markdown` | `false` | `true` when the message is Markdown. |
| `idempotency-key` | run, attempt, job and topic | Makes a repeated step safe. |
| `dry-run` | `false` | `true` to plan and price only. |
| `subetha-origin` | production | The server. |

Outputs: `message-id` and `microdollars` (what the publish cost, or its price for a dry run).

## Dev container feature `dba`

`features/src/dba` installs the `dba` CLI in a dev container or codespace. Codespaces have no OIDC
token for devicebasedauth.org, so the codespace is enrolled as a short-lived **device**: the owner
approves a link, the key stays in a 0600 file inside the container (`DBA_KEY_STORE=file`), and
`dba revoke` (or the dashboard) ends it before the codespace is deleted.

```jsonc
// .devcontainer/devcontainer.json
{
  "image": "mcr.microsoft.com/devcontainers/base:ubuntu",
  "features": {
    "ghcr.io/devcontainers/features/node:1": { "version": "22" },
    "ghcr.io/curtcox/dba-actions/dba:0.1.0": {}
  }
}
```

```bash
dba enroll --aud hashbin.org --action hashbin:content:read --name "codespace $CODESPACE_NAME" --lifetime 86400
```

| Option | Default | |
|--------|---------|---|
| `dbaRef` | pinned per release | The DBA commit the CLI is installed from (full SHA). |

The [feature package](https://github.com/users/curtcox/packages/container/package/dba-actions%2Fdba)
is public. To publish a new version, update `features/src/dba/devcontainer-feature.json` and
run [Publish dev container feature](https://github.com/curtcox/dba-actions/actions/workflows/publish-feature.yml)
on `main`. Select `verify_public` to test a published version without publishing it again.

## License

MIT
