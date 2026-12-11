---
intentional: patch
---

Carries forward 0.6.2, which was never published: the release smoke test now extracts the Windows archive with Windows' own `tar`, because the Windows runner has no `unzip`. The `intentional` binary is unchanged.
