---
on:
  push:
    branches: [feat/RIAI-3810-env-pipeline-all]

permissions:
  contents: read
  pull-requests: read

safe-outputs:
  add-comment:
    target: "*"
    hide-older-comments: true

tools:
  github:
---

# Changelog Summary

Review the commits that were just pushed to this branch. Find the open pull request for this branch and post a comment with a concise, non-technical changelog summary suitable for stakeholders and team leads.

- Group into: New Features, Improvements, Bug Fixes, Maintenance
- Only include categories that have entries
- Use plain language, no file paths or commit hashes
- Focus on what changed from a platform perspective
- Link to relevant pull requests where possible
- Keep it concise

If no action is needed, call noop with a message explaining why.
