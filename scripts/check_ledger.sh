#!/usr/bin/env bash

failures=0

fail() {
    echo "[FAIL] $1" >&2
    failures=$(( failures + 1 ))
}

check_structure() {
    echo "Phase 1: Structure"
    local dir
    for dir in batches scripts tests/sample_batches; do
        [[ -d "$dir" ]] || fail "missing directory: $dir"
    done
    [[ -f tests/expected_output.txt ]] || fail "missing file: tests/expected_output.txt"
}

check_scripts() {
    echo "Phase 2: Script hygiene and syntax"
    local script first_line
    for script in scripts/*.sh; do
        first_line=""
        IFS= read -r first_line < "$script"
        if [[ "$first_line" != "#!/usr/bin/env bash" && "$first_line" != "#!/bin/bash" ]]; then
            fail "bad shebang: $script"
        fi
        [[ -x "$script" ]] || fail "not executable: $script"
        bash -n "$script" || fail "syntax error: $script"
    done
}

check_secrets() {
    echo "Phase 3: Secret scan"
    local matches
    matches=$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/)
    if [[ -n "$matches" ]]; then
        echo "$matches" >&2
        fail "possible secret found"
    fi
}

check_batches() {
    echo "Phase 4: CSV schema validation"
    local file tx_id category status amount extra line_no
    for file in batches/*.csv; do
        if [[ ! -s "$file" ]]; then
            fail "empty or missing CSV: $file"
            continue
        fi
        line_no=0
        while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id" ]]; do
            line_no=$(( line_no + 1 ))
            if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                fail "$file line $line_no: expected 4 columns"
            fi
            [[ "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]] || fail "$file line $line_no: invalid status '$status'"
            [[ "$amount" =~ ^[0-9]+$ ]] || fail "$file line $line_no: invalid amount '$amount'"
        done < "$file"
    done
}

check_functional_test() {
    echo "Phase 5: Functional test"
    diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt \
        || fail "report does not match tests/expected_output.txt"
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi
