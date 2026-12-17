# Release compatibility rules

Every published version has to stay usable after the next one ships. A release
adds a new version; it never revokes an old one. These rules are part of the
release checklist and are checked during the public verification step.

## What the origin keeps

- `files/Gate-<version>-windows-x64.zip` and
  `files/gate-<version>-android-arm64-v8a.apk` stay in place forever. The
  deploy script only copies the new files under new names; it never deletes or
  overwrites an older package or setup.
- `files/Gate-Setup-<version>-x64.exe` stays in place as well, so an older
  release page keeps working.
- `notes/<version>/index.html` stays reachable. Only `notes/index.html` (the
  "latest" page) and `latest.json` move forward; both are copied into
  `/srv/gate-backups/gate-<version>-before-<run>/` before they are replaced.
- GitHub releases in `skykov/gate-dist` are never deleted or edited after they
  are published.

## What old clients rely on

- `latest.json` keeps `"schema_version": 1`. Existing fields keep their names,
  types and meaning; new fields are additive and optional. An older client
  must still be able to parse the manifest, download the package for its
  platform and verify its size and SHA-256.
- Each artifact's `url` still ends in the exact asset name. The origin mirror
  `/files/<name>` and the GitHub release both serve the same bytes.
- Old clients are prompted, not forced. Their own update check (on launch or
  from the update card) sees the new version, shows the `update_available`
  notice and offers the download. No deadline or forced upgrade exists, and
  the previous version keeps running normally until the user installs the
  new one.
- The update fallback order stays: manifest URL first, self-hosted origin
  `/files/<name>` second. Both must answer for the newly published release.

## Backups and rollback

- Before any deploy, the current `latest.json` and `notes/index.html` are
  copied to `/srv/gate-backups/gate-<version>-before-<run>/`. Older backups
  stay on the server; removing any of them needs the owner's approval.
- The deploy script rolls back every replaced file from that backup when the
  copy fails half way.
- Rollback to a previous version means restoring its `latest.json` (from its
  backup) and letting the files, notes and GitHub release that are still in
  place answer again. No package has to be uploaded a second time.

## Testing without breaking the working copy

- New builds are validated in CI, in the release assembly directory and in an
  isolated copy or separate window. Never replace a working installed copy on
  the machine while checking a new version.
- After deploying a release, run the public verification, which now covers:
  the new version (manifest, files, notes, headers, service, host hashes) and
  the previous release (notes page and all three packages still answer 200
  with unchanged sizes), plus a spot check of an older release.

## Checklist for each release

1. Backup the current `latest.json` and `notes/index.html` on the origin.
2. Copy only new files; keep existing `files/` and `notes/` entries untouched.
3. Confirm the new version's manifest, packages, notes and headers.
4. Confirm the previous version's notes and packages are still downloadable.
5. Record the run id, commit, SHA-256 values and the compatibility check
   output in `docs/HANDOVER.md`.
