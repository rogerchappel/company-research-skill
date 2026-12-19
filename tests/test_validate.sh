#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cp -R "$root"/. "$tmp/package"
# Avoid copying Git metadata when tests run in a checkout.
rm -rf "$tmp/package/.git"

expect_failure() {
  local description=$1
  local expected=$2
  local output
  if output=$(bash "$root/scripts/validate.sh" "$tmp/package" 2>&1); then
    echo "expected validation failure: $description" >&2
    exit 1
  fi
  if [[ $output != *"$expected"* ]]; then
    echo "unexpected validation error for $description: $output" >&2
    exit 1
  fi
}

bash "$root/scripts/validate.sh" "$tmp/package"

python3 - "$tmp/package/fixtures/company-research-input.json" <<'PY'
import json
import sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    value = json.load(handle)
value["company"] = 42
with open(path, "w", encoding="utf-8") as handle:
    json.dump(value, handle)
PY
expect_failure "non-string company" "company must be a non-empty string"

cp "$root/fixtures/company-research-input.json" "$tmp/package/fixtures/company-research-input.json"
python3 - "$tmp/package/fixtures/company-research-input.json" <<'PY'
import json
import sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    value = json.load(handle)
value["website"] = "https:// example.com"
with open(path, "w", encoding="utf-8") as handle:
    json.dump(value, handle)
PY
expect_failure "malformed website" "website must be an absolute http(s) URL"

cp "$root/fixtures/company-research-input.json" "$tmp/package/fixtures/company-research-input.json"
python3 - "$tmp/package/fixtures/company-research-input.json" <<'PY'
import json, sys
path=sys.argv[1]
with open(path, encoding="utf-8") as f: value=json.load(f)
value["website"] = "https://exa mple.com"
with open(path, "w", encoding="utf-8") as f: json.dump(value,f)
PY
expect_failure "website hostname containing whitespace" "website must be an absolute http(s) URL"

cp "$root/fixtures/company-research-input.json" "$tmp/package/fixtures/company-research-input.json"
python3 - "$tmp/package/fixtures/company-research-input.json" <<'PYCASE'
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    value = json.load(handle)
value["website"] = "https://example.com:65536/path"
with open(path, "w", encoding="utf-8") as handle:
    json.dump(value, handle)
PYCASE
expect_failure "website with out-of-range port" "website must be an absolute http(s) URL"
echo "validator contract tests ok"
