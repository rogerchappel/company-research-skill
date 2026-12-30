#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

copy_package() {
  local destination=$1
  mkdir -p "$destination"
  cp -R "$root/docs" "$root/fixtures" "$destination/"
  mkdir -p "$destination/scripts"
  find "$root/scripts" -maxdepth 1 -type f ! -name 'test-validate.sh' \
    -exec cp {} "$destination/scripts/" \;
  mkdir -p "$destination/.github/workflows"
  cp "$root/.github/workflows/ci.yml" "$destination/.github/workflows/ci.yml"
  cp "$root/README.md" "$root/SKILL.md" "$root/LICENSE" "$root/SECURITY.md" \
    "$root/CONTRIBUTING.md" "$root/CHANGELOG.md" "$destination/"
}

expect_failure() {
  local package=$1
  local description=$2
  local expected=${3:-}
  local output
  if output=$(bash "$root/scripts/validate.sh" "$package" 2>&1); then
    echo "expected validation failure: $description" >&2
    exit 1
  fi
  if [[ -n $expected && $output != *"$expected"* ]]; then
    echo "validation failure for $description did not include: $expected" >&2
    echo "$output" >&2
    exit 1
  fi
}

bash "$root/scripts/validate.sh" "$root"

missing_ci=$tmp/missing-ci
copy_package "$missing_ci"
rm "$missing_ci/.github/workflows/ci.yml"
expect_failure "$missing_ci" "missing CI workflow" "missing or empty required file: .github/workflows/ci.yml"

required_files=(
  README.md
  SKILL.md
  docs/research-brief-template.md
  docs/source-policy.md
  fixtures/company-research-input.json
  LICENSE
  SECURITY.md
  CONTRIBUTING.md
  CHANGELOG.md
)
for required_file in "${required_files[@]}"; do
  missing_file=$tmp/missing-required-file
  copy_package "$missing_file"
  rm "$missing_file/$required_file"
  expect_failure "$missing_file" "missing required file: $required_file" \
    "missing or empty required file: $required_file"
done

expect_fixture_failure() {
  local description=$1
  local expected=$2
  shift 2
  local package=$tmp/invalid-${description//[^a-zA-Z0-9]/-}
  copy_package "$package"
  python3 - "$package/fixtures/company-research-input.json" "$@" <<'PYCASE'
import json, sys
path, mode, value = sys.argv[1:]
if mode == "raw":
    open(path, "w", encoding="utf-8").write(value)
else:
    with open(path, encoding="utf-8") as handle:
        fixture = json.load(handle)
    if mode == "root":
        fixture = json.loads(value)
    elif mode == "field":
        field, replacement = value.split("=", 1)
        fixture[field] = json.loads(replacement)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(fixture, handle)
PYCASE
  expect_failure "$package" "$description" "$expected"
}

expect_fixture_failure "malformed-json" "invalid company research input:" raw '{"company":'
expect_fixture_failure "array-root" "root must be an object" root '[]'
expect_fixture_failure "null-root" "root must be an object" root 'null'
expect_fixture_failure "sources-not-list" "requiredSources must be a non-empty list" field 'requiredSources="news"'
expect_fixture_failure "relative-url" "website must be an absolute http(s) URL" field 'website="//example.com/path"'
expect_fixture_failure "unsupported-scheme" "website must be an absolute http(s) URL" field 'website="ftp://example.com"'
expect_fixture_failure "missing-hostname" "website must be an absolute http(s) URL" field 'website="https:///path"'
expect_fixture_failure "single-label-website-hostname" "website must be an absolute http(s) URL" field 'website="https://localhost"'
for blocked_ip in "127.0.0.1" "10.0.0.8" "172.16.0.1" "192.168.1.2" "169.254.1.1" "::1" "fc00::1"; do
  if [[ $blocked_ip == *:* ]]; then
    ip_url="https://[$blocked_ip]/"
  else
    ip_url="https://$blocked_ip/"
  fi
  expect_fixture_failure "non-public-website-ip-$blocked_ip" "website host must be a public hostname" field "website=\"$ip_url\""
done
for public_ip in "8.8.8.8" "2606:4700:4700::1111"; do
  if [[ $public_ip == *:* ]]; then
    ip_url="https://[$public_ip]/"
  else
    ip_url="https://$public_ip/"
  fi
  valid_ip_website=$tmp/valid-public-ip-${public_ip//[^a-zA-Z0-9]/-}
  copy_package "$valid_ip_website"
  python3 - "$valid_ip_website/fixtures/company-research-input.json" "$ip_url" <<'PYCASE'
import json, sys
path, website = sys.argv[1:]
with open(path, encoding="utf-8") as handle:
    value = json.load(handle)
value.pop("domain", None)
value["website"] = website
with open(path, "w", encoding="utf-8") as handle:
    json.dump(value, handle)
PYCASE
  bash "$root/scripts/validate.sh" "$valid_ip_website"
done
expect_fixture_failure "numeric-final-domain" "domain must be a valid primary domain" field 'domain="example.123"'
expect_fixture_failure "numeric-final-website-host" "website must be an absolute http(s) URL" field 'website="https://example.123"'
expect_fixture_failure "numeric-ip-like-domain" "domain must be a valid primary domain" field 'domain="192.168.1.1"'
expect_fixture_failure "numeric-ip-like-website-host" "website host must be a public hostname" field 'website="https://192.168.1.1"'
expect_fixture_failure "trailing-dot-domain" "domain must be a valid primary domain" field 'domain="example.com."'
expect_fixture_failure "empty-company" "company must be a non-empty string" field 'company="  "'
expect_fixture_failure "empty-purpose" "purpose must be a non-empty string" field 'purpose=""'
expect_fixture_failure "optional-scope-type" "optional scope must be a non-empty string" field 'scope=42'

workflow=$root/.github/workflows/ci.yml
grep -Fqx 'permissions:' "$workflow"
grep -Fqx '  contents: read' "$workflow"
grep -Fq 'uses: actions/checkout@v5' "$workflow"

missing_fixture=$tmp/missing-fixture
copy_package "$missing_fixture"
rm "$missing_fixture/fixtures/company-research-input.json"
expect_failure "$missing_fixture" "missing fixture" \
  "missing or empty required file: fixtures/company-research-input.json"

empty_fixture=$tmp/empty-fixture
copy_package "$empty_fixture"
: > "$empty_fixture/fixtures/company-research-input.json"
expect_failure "$empty_fixture" "empty fixture" \
  "missing or empty required file: fixtures/company-research-input.json"

valid_domain=$tmp/valid-domain
copy_package "$valid_domain"
valid_idn_domain=$tmp/valid-idn-domain
copy_package "$valid_idn_domain"
python3 - "$valid_idn_domain/fixtures/company-research-input.json" <<'PYCASE'
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    value = json.load(handle)
value.pop("website", None)
value["domain"] = "münich.de"
with open(path, "w", encoding="utf-8") as handle:
    json.dump(value, handle)
PYCASE
bash "$root/scripts/validate.sh" "$valid_idn_domain"

python3 - "$valid_domain/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value.pop("website")
value["domain"] = "research.example.com"
open(path, "w").write(json.dumps(value))
PY
bash "$root/scripts/validate.sh" "$valid_domain"

website_only=$tmp/website-only
copy_package "$website_only"
python3 - "$website_only/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value.pop("domain", None)
value["website"] = "https://www.example.com/research"
open(path, "w").write(json.dumps(value))
PY
bash "$root/scripts/validate.sh" "$website_only"

valid_http_website=$tmp/valid-http-website
copy_package "$valid_http_website"
python3 - "$valid_http_website/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value.pop("domain", None)
value["website"] = "http://example.com:8080/company/about"
open(path, "w").write(json.dumps(value))
PY
bash "$root/scripts/validate.sh" "$valid_http_website"

valid_public_ip_website=$tmp/valid-public-ip-website
copy_package "$valid_public_ip_website"
python3 - "$valid_public_ip_website/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value.pop("domain", None)
value["website"] = "https://8.8.8.8/"
open(path, "w").write(json.dumps(value))
PY
bash "$root/scripts/validate.sh" "$valid_public_ip_website"

for invalid_website in \
  "https://example.com:bad-port" \
  "https:// example.com" \
  " https://example.com " \
  "https://-example.com" \
  "https://user:password@example.com" \
  "https://example.com/?view=full" \
  "https://example.com/#section" \
  "https://example.com/path?view=full#section"; do
  malformed_website=$tmp/malformed-website-${invalid_website//[^a-zA-Z0-9]/-}
  copy_package "$malformed_website"
  python3 - "$malformed_website/fixtures/company-research-input.json" "$invalid_website" <<'PY'
import json, sys
path, website = sys.argv[1:]
value = json.load(open(path))
value.pop("domain", None)
value["website"] = website
open(path, "w").write(json.dumps(value))
PY
  expect_failure "$malformed_website" "malformed website: $invalid_website" \
    "website must be an absolute http(s) URL"
done

edit_file() {
  local path=$1
  local expression=$2
  local edited=$path.edited
  sed "$expression" "$path" > "$edited"
  mv "$edited" "$path"
}

missing_retrieval_date=$tmp/missing-retrieval-date
copy_package "$missing_retrieval_date"
edit_file "$missing_retrieval_date/docs/research-brief-template.md" '/- Retrieval date:/d'
expect_failure "$missing_retrieval_date" "missing retrieval date field" "- Retrieval date:"

missing_snapshot_date=$tmp/missing-snapshot-date
copy_package "$missing_snapshot_date"
edit_file "$missing_snapshot_date/docs/research-brief-template.md" '/- Snapshot as of:/d'
expect_failure "$missing_snapshot_date" "missing snapshot timing field" "- Snapshot as of:"

missing_table=$tmp/missing-table
copy_package "$missing_table"
edit_file "$missing_table/docs/research-brief-template.md" \
  '/| Claim | Source | Source tier | Retrieved |/d'
expect_failure "$missing_table" "missing Evidence Log table header"

undeclared_tier=$tmp/undeclared-tier
copy_package "$undeclared_tier"
edit_file "$undeclared_tier/docs/research-brief-template.md" \
  's/Primary \/ Registry \/ Secondary/Primary \/ Database \/ Secondary/'
expect_failure "$undeclared_tier" "undeclared source tier"

missing_policy_tier=$tmp/missing-policy-tier
copy_package "$missing_policy_tier"
edit_file "$missing_policy_tier/docs/source-policy.md" \
  's/`Registry`, or `Secondary`\./`Directory`, or `Secondary`./'
expect_failure "$missing_policy_tier" "missing policy tier label"

altered_policy_tier=$tmp/altered-policy-tier
copy_package "$altered_policy_tier"
edit_file "$altered_policy_tier/docs/source-policy.md" \
  's/`Registry`, or `Secondary`\./`Directory`, or `Secondary`./'
expect_failure "$altered_policy_tier" "altered policy tier label"

valid_policy=$tmp/valid-policy
copy_package "$valid_policy"
bash "$root/scripts/validate.sh" "$valid_policy"

missing_evidence_row=$tmp/missing-evidence-row
copy_package "$missing_evidence_row"
edit_file "$missing_evidence_row/docs/research-brief-template.md" \
  '/|  |  | Primary \/ Registry \/ Secondary |  |/d'
expect_failure "$missing_evidence_row" "missing Evidence Log example row"

wrong_company=$tmp/wrong-company
copy_package "$wrong_company"
python3 - "$wrong_company/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value["company"] = 42
open(path, "w").write(json.dumps(value))
PY
expect_failure "$wrong_company" "wrong-type company" "company must be a non-empty string"

missing_website=$tmp/missing-website
copy_package "$missing_website"
python3 - "$missing_website/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value.pop("website")
open(path, "w").write(json.dumps(value))
PY
expect_failure "$missing_website" "missing website or domain" "website or domain must be a non-empty string"

for invalid_domain in "not a domain" " example.com " "-example.com" "example..com"; do
  malformed_domain=$tmp/malformed-domain-${invalid_domain//[^a-zA-Z0-9]/-}
  copy_package "$malformed_domain"
  python3 - "$malformed_domain/fixtures/company-research-input.json" "$invalid_domain" <<'PY'
import json, sys
path, domain = sys.argv[1:]
value = json.load(open(path))
value.pop("website")
value["domain"] = domain
open(path, "w").write(json.dumps(value))
PY
  expect_failure "$malformed_domain" "malformed domain: $invalid_domain" "domain must be a valid primary domain"
done

empty_purpose=$tmp/empty-purpose
copy_package "$empty_purpose"
python3 - "$empty_purpose/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value["purpose"] = "  "
open(path, "w").write(json.dumps(value))
PY
expect_failure "$empty_purpose" "empty purpose" "purpose must be a non-empty string"

invalid_sources=$tmp/invalid-sources
copy_package "$invalid_sources"
python3 - "$invalid_sources/fixtures/company-research-input.json" <<'PY'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value["requiredSources"] = []
open(path, "w").write(json.dumps(value))
PY
expect_failure "$invalid_sources" "empty source list" "requiredSources must be a non-empty list"

blank_source_item=$tmp/blank-source-item
copy_package "$blank_source_item"
python3 - "$blank_source_item/fixtures/company-research-input.json" <<'PYCODE'
import json, sys
path = sys.argv[1]
value = json.load(open(path))
value["requiredSources"][0] = "  "
open(path, "w").write(json.dumps(value))
PYCODE
expect_failure "$blank_source_item" "blank required source item" \
  "requiredSources must be a non-empty list of non-empty strings"

invalid_source_entry=$tmp/invalid-source-entry
copy_package "$invalid_source_entry"
python3 - "$invalid_source_entry/fixtures/company-research-input.json" <<'PYCASE'
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    value = json.load(handle)
value["requiredSources"] = [1]
with open(path, "w", encoding="utf-8") as handle:
    json.dump(value, handle)
PYCASE
expect_failure "$invalid_source_entry" "non-object required source entry" \
  "requiredSources must be a non-empty list of non-empty strings"

for invalid_tier in "primary" "News" "official website"; do
  invalid_tier_dir=$tmp/invalid-tier
  copy_package "$invalid_tier_dir"
  python3 - "$invalid_tier_dir/fixtures/company-research-input.json" "$invalid_tier" <<'PYCODE'
import json, sys
path, tier = sys.argv[1:]
value = json.load(open(path))
value["requiredSources"] = [tier]
open(path, "w").write(json.dumps(value))
PYCODE
  expect_failure "$invalid_tier_dir" "invalid source tier: $invalid_tier" \
    "requiredSources entries must use exactly Primary, Registry, or Secondary"
done

echo "company-research-skill validation tests ok"
