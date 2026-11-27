# Tests: help, version, usage errors and option parsing.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

for opt in --help -h; do
  begin "help with ${opt}"
  run "${opt}"
  expect_rc 0
  for word in 'Usage: spf-grabber [OPTION]... [DOMAIN]...' --domains-file --output --mode --ipv4-only \
    --ipv6-only --cidr --collapse --allow-non-global --min-prefix4 --min-prefix6 --min-entries \
    --keep-going --strict --resolver --timeout --tries --quiet --verbose --help --version SPF_GRABBER_DIG; do
    case "${out}" in *"${word}"*) ;; *) problem "help lacks ${word}" ;; esac
  done
  if [ -n "${err}" ]; then problem 'help wrote to standard error'; fi
  end
done

# A release rewrites the version in the script only, so the expected version
# comes from the script's constant.
slurp "${TOOL}"
script="${ret}"
version="${script#*$'\n'readonly VERSION=\'}" version="${version%%\'*}"

begin 'the version constant holds a version'
case "${version}" in
  *[!0-9.]* | .* | *. | *..*) problem "no readonly VERSION='X.Y.Z' line in the script" ;;
  *.*.*) ;;
  *) problem "no readonly VERSION='X.Y.Z' line in the script" ;;
esac
end

for opt in --version -V; do
  begin "version with ${opt}"
  run "${opt}"
  expect_rc 0
  expect_out "spf-grabber ${version}"
  end
done

begin 'the version is held in one constant'
rest='' n='0'
# The boilerplate's START and END markers carry the boilerplate's own version.
while IFS= read -r line; do
  case "${line}" in '# --- BOILERPLATE '*' ---') ;; *) rest+="${line}"$'\n' ;; esac
done <<<"${script}"
while [ "${rest}" != "${rest#*"${version}"}" ]; do
  before="${rest%%"${version}"*}" rest="${rest#*"${version}"}"
  # A digit or dot next to it makes it part of an address or another number.
  case "${before: -1}${rest:0:1}" in *[0-9.]*) ;; *) n="$((n + 1))" ;; esac
done
if [ "${n}" -ne 1 ]; then problem "${version} appears ${n} times in the script"; fi
end

while IFS='|' read -r label args message; do
  begin "usage error: ${label}"
  read -r -a argv <<<"${args}"
  run "${argv[@]}"
  expect_rc 2
  expect_err "spf-grabber: error: ${message}" "; try 'spf-grabber --help' for more information"
  expect_out
  expect_query_count 0
  end
done <<'EOF'
no domain|-4|no domain given
unknown long option|--bogus example.com|unknown option '--bogus'
unknown short option|-x example.com|unknown option '-x'
missing value|example.com --output|option '--output' requires a value
value for a flag|--cidr=yes example.com|option '--cidr' takes no value
-4 with -6|-4 -6 example.com|options -4 and -6 exclude each other
long -4 with -6|--ipv4-only --ipv6-only example.com|options -4 and -6 exclude each other
bundled -4 with -6|-46 example.com|options -4 and -6 exclude each other
empty label|example..com|invalid domain 'example..com'
leading dot|.example.com|invalid domain '.example.com'
two trailing dots|example.com..|invalid domain 'example.com..'
invalid character|exa!mple.com|invalid domain 'exa!mple.com'
invalid mode|--mode 999 example.com|invalid mode '999'
symbolic mode|--mode u=rw example.com|invalid mode 'u=rw'
five-digit mode|--mode 06444 example.com|invalid mode '06444'
mode without output|--mode 0600 example.com|option --mode needs --output
output to -|-o - example.com|'-' is no output file; without --output the list goes to standard output
min-prefix4 too long|--min-prefix4 33 example.com|invalid value '33' for --min-prefix4
min-prefix4 leading zero|--min-prefix4=08 example.com|invalid value '08' for --min-prefix4
min-prefix6 too long|--min-prefix6 129 example.com|invalid value '129' for --min-prefix6
min-entries negative|--min-entries -1 example.com|invalid value '-1' for --min-entries
min-entries not a number|--min-entries x example.com|invalid value 'x' for --min-entries
timeout zero|--timeout 0 example.com|invalid value '0' for --timeout
tries zero|--tries=0 example.com|invalid value '0' for --tries
invalid resolver|--resolver ::: example.com|invalid resolver ':::'
missing domains file|-f /nonexistent/domains example.com|cannot read the domains file '/nonexistent/domains'
domains file is a directory|--domains-file /|cannot read the domains file '/'
EOF

begin 'usage error: invalid domain with a space names the value'
run 'exa mple.com'
expect_rc 2
expect_err "invalid domain 'exa mple.com'"
end

begin 'usage error: an internationalized name asks for the A-label form'
run 'bücher.example'
expect_rc 2
expect_err "invalid domain 'bücher.example'" 'A-label (xn--) form'
end

begin 'usage error: a label longer than 63 characters'
label="$(printf 'a%.0s' {1..64})"
run "${label}.example.com"
expect_rc 2
expect_err "invalid domain '${label}.example.com'"
end

begin 'usage error: a name longer than 253 characters'
label="$(printf 'a%.0s' {1..60})"
long="${label}.${label}.${label}.${label}.${label}"
run "${long}"
expect_rc 2
expect_err "invalid domain '${long}'"
end

begin 'a name of 253 characters with labels of 63 is accepted'
label="$(printf 'a%.0s' {1..63})"
long="${label}.${label}.${label}.$(printf 'b%.0s' {1..61})"
printf '%s TXT "v=spf1 ip4:45.67.89.4 -all"\n' "${long}" | zone
run "${long}."
expect_rc 0
expect_out '45.67.89.4'
end

begin 'usage error: an empty output file name'
run -o '' example.com
expect_rc 2
expect_err 'the output file name is empty'
end

begin 'the shell check refuses a shell that is not Bash'
(
  unset BASH_VERSION
  # shellcheck source=/dev/null # only its first check runs, it exits there
  . "${TOOL}"
) >"${WORK}/stdout" 2>"${WORK}/stderr"
# shellcheck disable=SC2034 # read by expect_rc in tests/run.sh
rc="$?"
slurp "${WORK}/stderr" && err="${ret}"
expect_rc 1
# Sourced, the script takes the name of the runner, so only the text counts.
expect_err ': error: Bash 4.4 or newer is required'
end

begin 'a missing dig executable is exit status 1'
SPF_GRABBER_DIG='/nonexistent/dig' run example.com
expect_rc 1
expect_err "cannot run '/nonexistent/dig'" 'bind9-dnsutils or bind-utils'
end

begin 'the usage hint names the command as it was run'
ln -s -- "${TOOL}" "${WORK}/bin/spfg"
"${WORK}/bin/spfg" --bogus >"${WORK}/stdout" 2>"${WORK}/stderr"
# shellcheck disable=SC2034 # read by expect_rc in tests/run.sh
rc="$?"
slurp "${WORK}/stderr" && err="${ret}"
expect_rc 2
expect_err "spfg: error: unknown option '--bogus'; try 'spfg --help' for more information"
end

begin 'an unreadable standard input for -f - is a usage error that says so'
run -f - <&-
expect_rc 2
expect_err 'cannot read the domains from standard input'
end

begin 'a dig name that starts with a dash is a missing executable'
SPF_GRABBER_DIG='-p' run example.com
expect_rc 1
expect_err "cannot run '-p'"
end

begin 'long options take the value after = or as the next argument'
record 'v=spf1'
run --min-entries=0 example.com
expect_rc 0
expect_out
run --min-entries 0 example.com
expect_rc 0
end

begin 'bundled short flags and an attached short option value'
simple_zone
printf '%s\n' example.com >"${OUT_DIR}/domains"
run -4qf"${OUT_DIR}/domains"
expect_rc 0
expect_out '45.67.89.0/24'
end

begin '-- ends the options'
run -- -4
expect_rc 1
expect_err 'spf-grabber: error: -4: no SPF record found'
expect_queries 1 '-4. TXT'
end
