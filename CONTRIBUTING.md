# Contributing

Participants are expected to follow the
[Code of Conduct](./CODE_OF_CONDUCT.md).

## Issues

Security vulnerabilities are **not** tracked in public issues until
addressed; see **[SECURITY.md](./SECURITY.md)**.

Use [GitHub Issues](https://github.com/garretpatten/ubuntu-setup-scripts/issues)
with the **Bug report** or **Feature request** form. Include the Ubuntu
version and the script path involved (redact private paths and secrets).

## Pull requests

- Branch from **`master`**, focused scope per PR.
- **All commits must be signed.** See
  [signed-commits](https://github.com/garretpatten/github-standards/blob/master/signed-commits.md).
- One approving review, including a
  [codeowner](./.github/CODEOWNERS), is required to merge.
- AI-generated contributions (Opencode, Grok, Grok Bots) are acceptable
  provided they meet every other standard: signed commits, passing
  checks, no secrets, correct documentation.
- Dotfiles are consumed read-only from the standalone clone at **`~/Projects/dotfiles`**; never add a nested copy of the dotfiles files inside this repository (see [`AGENTS.md`](./AGENTS.md)).

### Checks (from repo root)

```bash
npm ci

./scripts/check-shellcheck.sh

npx prettier --check .
npx markdownlint-cli2 "**/*.md" "#node_modules"

yamllint -f standard .
```

When you touch shell files, also run **shfmt**
(`shfmt -d <changed shell files>`); when you touch shell or workflow
behavior, run the unit tests with `npm run test:shell`. Lint and format
checks in CI come from the
[`quality-checks`](https://github.com/garretpatten/github-standards/blob/master/ci-and-quality.md)
reusable workflow — keep them green locally before pushing.
