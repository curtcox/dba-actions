# dba-actions: work

The work list for this repository, in [Tasklines](https://github.com/curtcox/todo/blob/v0.2.0/docs/formats/tasklines.md):
the only record of what is done and what is left. Agents: see "Work tracking" in [AGENTS.md](AGENTS.md).

This list started on 2026-12-12 with no earlier work record; its open tasks are proposals drawn from
README.md. The work was planned in device-based-auth (B12, B17).

- @curt Owner can:decide,review,release,secrets,ops,legal
- @claude Coding agent can:sh,tests,docs
- @dba devicebasedauth.org, in ../device-based-auth

## Actions

- [x] `setup-dba`: exchange the job's GitHub OIDC token for a workload credential (DBA B17 VX5) ^setup-dba done:2026-12-03
- [x] `hashbin-publish`: publish with the workload credential and attach DBA provenance (DBA B17 VX12) ^hashbin-publish done:2026-12-03
- [x] `dba` dev container feature (DBA B12 GH9) ^devcontainer-feature done:2026-12-03
- [x] Publish the dev container feature to GHCR (`devcontainer features publish features/src --namespace curtcox/dba-actions`), and update README.md ^ghcr-feature needs:ops who:curt done:2026-12-31
  2026-12-18: run 50345212668 published public ghcr.io/curtcox/dba-actions/dba:0.1.0. Run 50345447123 installed it anonymously in a fresh dev container, confirmed DBA_KEY_STORE=file and ran dba --help. README uses the published tag.
  Owner 2026-12-31 (asked in session): tick it.
- [x] README: make the trust policy from a terminal, and name the one-time link on each site ^owner-setup-docs needs:docs who:claude done:2026-12-21
  The `policy` input says to take the `wtp_…` id "from the dashboard". DBA now adds and lists trust policies from its CLI and MCP by change request (`dba workload policies add --file …`, `list`, DBA ^trust-policy-requests), so give that command with an example policy file. Also say once, near the top, that `cronly-job`, `subetha-notify` and `hashbin-publish` need the owner's DBA account linked on that site first, which today is a browser sign-in there (each site's ^dba-account-terminal or ^dba-link-terminal would remove it).
  Documented the DBA CLI and MCP trust-policy flow with a scope-limited example and one-time account linking for Cronly, HashBin and SubEtha. ShellCheck and all five action and install shell suites passed.
- [ ] Install the CLI from npm instead of the pinned `dba-ref` commit, once it is published ^cli-from-npm
  - [x] `@devicebasedauth/cli` published to npm (DBA `^L14`) ^dba-npm who:dba #external done:2026-12-27
    Finished in device-based-auth as ^L14 on 2026-12-16 (tasklines audit --fix)
- [x] `cronly-job` and `subetha-notify`: run or save a cronly job and publish to a SubEtha topic with the workload credential (DBA B12 GH9) ^cronly-subetha-actions done:2026-12-14
  cronly-job/ and subetha-notify/ with stub-dba tests (test/cronly.test.sh, test/notify.test.sh) in CI; README documents both
