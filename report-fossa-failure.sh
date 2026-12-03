#!/bin/sh
# Handles a failed `fossa analyze` or `fossa test`. A license violation found
# by `fossa test` fails the job. Any other failure, such as a FOSSA outage, is
# reported to Sentry and does not fail the job.
#
# Environment:
#   ANALYZE_OUTCOME: outcome of the `fossa analyze` step
#   SENTRY_DSN: where to send the failure report
set -eu

work_dir=''
trap 'rm -rf "$work_dir"' EXIT
trap 'exit 1' INT TERM

# Usage: report <stage> <logfile>. Installs the Sentry CLI into a temporary
# directory, off PATH, and sends one event with the last lines of the log.
# Reporting is best effort: if any part fails, it prints a warning and returns 0.
report() {
  error_msg=$(grep -zoP '(?<=>>> Relevant errors\n\n    Error\n\n      ).*?(?=\n)' "$2") \
    || error_msg='unknown error message'

  # A fixed release keeps FOSSA failures out of the caller's releases.
  if work_dir=$(mktemp -d) \
    && curl -fsSL https://cli.sentry.dev/install -o "$work_dir/install" \
    && SENTRY_INSTALL_DIR="$work_dir" bash "$work_dir/install" \
      --no-modify-path --no-completions --no-agent-skills \
    && "$work_dir/sentry" event send \
      --release fossa-ci \
      -m "$1: $error_msg" \
      -t "repo:$GITHUB_REPOSITORY" \
      -e "url:$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID" \
      --logfile "$2"; then
    return 0
  fi
  printf '::warning::Could not report the FOSSA %s failure to Sentry\n' "$1"
}

if [ "$ANALYZE_OUTCOME" = failure ]; then
  report analyze analyze_logs.txt
  exit 0
fi

if grep -q "The scan has revealed issues. Number of issues found:" test_logs.txt; then
  cat <<'EOF'

🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 

Eep! It seems that this PR introduces a license violation. Did you add any libraries? Do they use the GPL or some weird license? Am I a confused bot? If you need a hand, cc: @getsentry/dev-infra in a comment. 🙏

🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 🛑 
Open-Source Legal Policy: https://www.notion.so/sentry/Open-Source-Legal-Policy-ac4885d265cb4d7898a01c060b061e42#ac4885d265cb4d7898a01c060b061e42
If the license violation is good to ignore, check this document on steps to clear the issue: https://www.notion.so/sentry/How-to-Clear-License-Compliance-Issues-in-FOSSA-0484468727ba46f5be2e4656bae54507
EOF
  exit 1
fi

report test test_logs.txt
