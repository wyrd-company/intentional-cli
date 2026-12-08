---
intentional: minor
intentional-docs: patch
---

Set the GitHub Action's `command` input to `none` to install Intentional on `PATH` for later steps. Omitting the input runs `check`. The Action retries failed downloads, for at most 2 minutes, and verifies the archive before installing.
