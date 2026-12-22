# company-research-skill

Local-first company research workflow for agent runs that need sourced,
reviewable company briefs without mixing facts, assumptions, and outreach copy.

## Requirements

- Bash
- Python 3.10 or newer. CI tests the validator on Python 3.10, 3.12, and 3.14.

## Quickstart

```sh
bash scripts/validate.sh
```

Use the skill instructions in `SKILL.md` with a non-empty `company`, `purpose`,
and `requiredSources` list containing exact `Primary`, `Registry`, or `Secondary`
labels, plus at least one of `website` or `domain`. Optional
`scope`, `geography`, and `dateRange` values must be non-empty strings when
supplied. `website` accepts a trimmed absolute HTTP(S) URL with a valid hostname
and port, no whitespace, and no embedded username or password; paths are allowed,
but query strings and fragments are rejected. `domain` accepts a DNS-style
primary domain with at
least two dot-separated labels (for example, `example.com`), without a scheme,
path, port, or surrounding whitespace. The fixture below is a valid safe starter
input:

```sh
cat fixtures/company-research-input.json
```

## What It Produces

- Company snapshot with source links and retrieval dates.
- Product, customer, and positioning notes.
- Funding, hiring, compliance, and risk signals when available.
- Open questions separated from verified facts.
- A short evidence log that reviewers can audit before reuse.

## Repository Layout

- `SKILL.md` - reusable agent instructions.
- `fixtures/company-research-input.json` - minimal sample research brief.
- `docs/research-brief-template.md` - output template for completed research.
- `docs/source-policy.md` - source quality tiers and minimum evidence rules.
- `scripts/validate.sh` - package and Evidence Log contract validation.
- `scripts/test-validate.sh` - authoritative offline positive and negative validation suite, including malformed-package cases.

## Safety And Limitations

- This skill is a research workflow scaffold, not a source of verified company
  data by itself.
- Use public or user-provided sources only, and check generated findings against
  primary sources such as the company site, filings, or official announcements.
- Do not infer private employee, customer, financial, credential, or personal
  contact data.
- Mark stale, conflicting, or unsourced information as an open question.
- This skill organizes research; it does not replace legal, investment, or
  compliance review.

## Verify

```sh
bash scripts/validate.sh
```

CI runs both `bash scripts/test-validate.sh` and `bash scripts/validate.sh` on every push and pull request. The test suite is the authoritative offline positive and negative coverage; `tests/test_validate.sh` is a legacy, narrower duplicate and is not part of CI.

The validation script enforces required release files, the documented company
research input contract, the Evidence Log table schema, and the exact `Primary`,
`Registry`, and `Secondary` source-tier vocabulary declared by the source policy. Run the offline executable coverage, including malformed-template cases, with:

```sh
bash scripts/test-validate.sh
```

## License

MIT
