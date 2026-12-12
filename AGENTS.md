# Release policy

- Every new requested build or update that is published must receive a new, unique Git tag and GitHub Release, with its own IPA and verification report.
- Keep all existing published releases, tags, and assets intact for rollback. Never replace an existing release asset, reuse an existing release tag, or delete an older release unless the user explicitly requests that specific operation.
- Mark experimental builds as prereleases; keep the latest stable release available. Verify the uploaded IPA digest and provide the new release link.
- Keep the user's pinned Twitter 11.98 base unless the user explicitly requests a different base.
