# Cutting a release

The pipeline is four steps and every step verifies its own output. Nothing here
touches a third-party account: builds come from our Actions run, the mirror is
`skykov/gate-dist`, and the origin is `dl.903333.xyz`.

```bash
# 1. build (Actions) — always pass nothing for the version, it comes from Cargo.toml
gh workflow run gate-build.yml -R skykov/gate --ref main -f only=all

# 2. assemble: manifest + notes + checksums, into ../_release/gate-<version>
python tool/release/assemble_release.py <version> <run>        # lives in _tmp historically
python tool/gate_release_notes.py --artifacts ../_release/gate-<version> \
    --version <version> --out ../_release/gate-<version>/notes-<version>.html \
    --highlights ../_release/highlights-<version>.md

# 3. mirror release + upload
python tool/release/publish_release.py <version> <run>

# 4. origin
scp tool/release/stage_release.sh ubuntu@168.107.49.56:/tmp/
ssh ubuntu@168.107.49.56 'bash /tmp/stage_release.sh <version> <run>'
python tool/gate_deploy_stage.py --release ../_release/gate-<version> \
    --stage /tmp/gate-final-<run> --run <run> --out /tmp/deploy-<version>.sh
scp /tmp/deploy-<version>.sh ubuntu@168.107.49.56:/tmp/ && ssh ubuntu@168.107.49.56 'sudo -n bash /tmp/deploy-<version>.sh'

# 5. prove it from the host that serves it
scp tool/release/verify_release.sh ubuntu@168.107.49.56:/tmp/
ssh ubuntu@168.107.49.56 'bash /tmp/verify_release.sh <version>'
```

Write the result of step 5 into `../_release/gate-<version>/public-verification.txt`
and add a `## <version>` section to `docs/HANDOVER.md`.

## Notes that cost an hour each to learn

* `assemble_release.py` takes the directory **name** under `_artifacts`, not the
  run id; handing it a run id fails with `FileNotFoundError`.
* `gh release create` with several large files dies with `HTTP 408`; the mirror
  release is created through `gh api --input <json>` and each asset is uploaded
  by `curl` (what `publish_release.py` does).
* `gh api --jq` inside PowerShell loses its quoting; keep the query in Python.
* the deploy script embeds the expected sizes and digests, so it must be
  regenerated after `stage_release.sh` has run on the host.
* a push through a local HTTP proxy that has gone stale fails as
  `schannel: failed to receive handshake`; pushing through the SSH SOCKS tunnel
  (`http.proxy=socks5h://127.0.0.1:11080`) works.
