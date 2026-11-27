# Tests: keep going, exit statuses, quiet and verbose output.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

begin '--keep-going skips a domain that fails permanently, exit status 3'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 -all"
example.net TXT "v=spf1 ip4:81.2.69.144 +all"
EOF
run --keep-going example.net example.com
expect_rc 3
expect_out '45.67.89.4'
expect_err "example.net: '+all' authorizes every address" 'example.net: skipped, it contributes nothing (--keep-going)'
end

begin '--keep-going writes the list with exit status 3'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 -all"
example.net TXT "v=spf1 bogus"
EOF
run -k -o "${OUT_DIR}/list.txt" example.com example.net
expect_rc 3
expect_file "${OUT_DIR}/list.txt" '45.67.89.4'
expect_files 'list.txt'
end

begin '--keep-going: the skip notice stays visible with --quiet'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 -all"
example.net TXT "v=spf1 bogus"
EOF
run -k -q example.com example.net
expect_rc 3
expect_err 'example.net: skipped'
end

begin '--keep-going: nothing left is exit status 1'
record 'v=spf1 bogus'
run -k example.com
expect_rc 1
expect_err 'the list has 0 entries'
end

begin 'without --keep-going a permanent failure writes nothing, exit status 1'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 -all"
example.net TXT "v=spf1 bogus"
EOF
run example.com example.net
expect_rc 1
expect_out
expect_err "example.net: syntax error in term 'bogus'"
expect_no_err 'skipped'
end

begin 'exit status 0 and only the list on standard output, warnings on standard error'
record 'v=spf1 ip4:45.67.89.4 ip4:10.0.0.1 ptr -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err 'spf-grabber: warning: example.com: ip4:10.0.0.1: dropped 10.0.0.1/32' \
  "spf-grabber: warning: example.com: 'ptr' cannot"
end

begin '--quiet suppresses warnings, not errors'
record 'v=spf1 ip4:45.67.89.4 ip4:10.0.0.1 ptr -all'
run -q example.com
expect_rc 0
if [ -n "${err}" ]; then problem "standard error is not empty: ${err}"; fi
record 'v=spf1 bogus'
run -q example.com
expect_rc 1
expect_err 'spf-grabber: error: example.com: 2 SPF records found'
end

begin '--verbose traces lookups and the origin of every network'
zone <<'EOF'
example.com TXT "v=spf1 mx include:_spf.example.net -all"
example.com MX 10 mail.example.com.
mail.example.com A 45.67.89.25
_spf.example.net TXT "v=spf1 ip4:81.2.69.0/24 -all"
EOF
run -v example.com
expect_rc 0
expect_out '45.67.89.25' '81.2.69.0/24'
expect_err 'spf-grabber: info: example.com: example.com TXT: NOERROR, 1 record(s)' \
  'spf-grabber: info: example.com: mx (mail.example.com A): 45.67.89.25/32' \
  'spf-grabber: info: example.com: mail.example.com AAAA: NOERROR, 0 record(s)' \
  'spf-grabber: info: example.com > include:_spf.example.net: ip4:81.2.69.0/24: 81.2.69.0/24'
end

# 1.0.0 failed both runs: the last message's failed write became the status.
begin '--verbose with an unwritable standard error still prints the list'
simple_zone
run_full_stderr -v example.com
expect_rc 0
expect_out '45.67.89.0/24' '2a0f:1234:5678::/48'
end

begin '--verbose with an unwritable standard error still writes --output'
simple_zone
run_full_stderr -v -o "${OUT_DIR}/list.txt" example.com
expect_rc 0
expect_file "${OUT_DIR}/list.txt" '45.67.89.0/24' '2a0f:1234:5678::/48'
end

begin 'a failed write to standard output is exit status 1 with one message'
simple_zone
"${TOOL}" example.com >/dev/full 2>"${WORK}/stderr"
# shellcheck disable=SC2034 # read by expect_rc in tests/run.sh
rc="$?"
slurp "${WORK}/stderr" && err="${ret}"
expect_rc 1
expect_err 'spf-grabber: error: cannot write to standard output'
expect_no_err 'printf'
end

begin 'a signal during a DNS query ends the run at once and stops dig'
simple_zone
cat >"${WORK}/bin/slow-dig" <<EOF
#!/usr/bin/env bash
# Stand-in for dig: answers like tests/fake-dig, but only after 3 seconds.
set -u
: >"${WORK}/dig-started"
sleep 3
: >"${WORK}/dig-finished"
exec "${SPF_GRABBER_DIG}" "\$@"
EOF
"${REAL_CHMOD}" 0755 -- "${WORK}/bin/slow-dig"
rm -f -- "${WORK}/dig-started" "${WORK}/dig-finished"
SPF_GRABBER_DIG="${WORK}/bin/slow-dig" "${TOOL}" example.com >"${WORK}/stdout" 2>"${WORK}/stderr" &
pid="$!"
for ((n = 0; n < 200; n++)); do
  if [ -e "${WORK}/dig-started" ]; then break; fi
  sleep 0.05
done
start="${SECONDS}"
kill -TERM "${pid}"
wait "${pid}"
# shellcheck disable=SC2034 # read by expect_rc in tests/run.sh
rc="$?"
expect_rc 143
if [ "$((SECONDS - start))" -ge 2 ]; then problem 'the run waited for dig'; fi
sleep 4
if [ -e "${WORK}/dig-finished" ]; then problem 'dig kept running'; fi
end

begin 'an unusable TMPDIR is exit status 1 before any DNS query'
simple_zone
TMPDIR='/nonexistent' run example.com
expect_rc 1
expect_err "cannot create a temporary file in '/nonexistent'"
expect_query_count 0
end

begin 'every query name carries a trailing dot'
zone <<'EOF'
example.com TXT "v=spf1 a mx:example.net include:_spf.example.net -all"
example.com A 45.67.89.4
_spf.example.net TXT "v=spf1 -all"
EOF
run -q example.com
expect_rc 0
while read -r qname qtype; do
  case "${qname}" in *.) ;; *) problem "query without trailing dot: ${qname} ${qtype}" ;; esac
done <"${FAKE_DIG_LOG}"
expect_query_count 5
end
