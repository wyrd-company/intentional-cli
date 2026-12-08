---
intentional: minor
intentional-docs: patch
---

Set the GitHub Action's `command` input to `none` to install Intentional on `PATH` for later steps. Omitting the input runs `check`. The Action retries failed downloads, starting no retry after 2 minutes and stopping each attempt after 5 minutes, and verifies the archive before installing.
