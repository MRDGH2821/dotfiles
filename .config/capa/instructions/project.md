## Agent instruction sources

Edit this file for shared guidance. Use other files in
`.config/capa/instructions/` for project-specific context and
`.config/capa/rules/` for shared policies.

After editing these sources, run `mise run ai-setup` when `.config/capa/config.yaml`
exists. Otherwise, keep corresponding `AGENTS.md` sections in sync. Keep
editable sources outside `.agents/rules/`; Capa prunes that generated directory.

### Conditional guidance

Read the relevant rule before acting:

- Branching, committing, or creating a pull request: `.config/capa/rules/commits.md`.
- Committing or publishing or editing reviews, pull requests, issues, or comments: `.config/capa/rules/ai-attribution.md`.
- Recording AI-assisted work: `.config/capa/rules/ai-logs.md`.
- Reviewing on behalf of a human: `.config/capa/rules/ai-reviews.md`.
- Using mise or hk, or running project checks: `.config/capa/rules/tooling.md`.
- Adding app or library config resolution: `.config/capa/rules/config-directory.md`.

### Dependencies

Prefer lightweight, cross-platform dependencies. Use the project's package
manager, update relevant configuration and lockfiles, and document installation.

### Verification and documentation

If no relevant test or check exists, verify behavior directly. Update
documentation when setup or behavior changes.
