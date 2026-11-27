#!/usr/bin/env bash
# Bash required for: arrays, here-strings, read -d
#
# Run the spf-grabber tests: one line per test ("ok N - NAME", or "not ok N -
# NAME" followed by details), then a summary; the exit status is 1 if a test
# failed. DNS is simulated by tests/fake-dig through SPF_GRABBER_DIG, so no
# network is needed. Temporary files go below TMPDIR (default /var/tmp) and
# are removed at the end. Run the tests as a regular user, not as root.
#
# Usage: bash tests/run.sh
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

set -u
export LC_ALL='C'
shopt -s nullglob dotglob
exec </dev/null

case "${BASH_SOURCE[0]}" in */*) TESTS_DIR="${BASH_SOURCE[0]%/*}" ;; *) TESTS_DIR='.' ;; esac
TESTS_DIR="$(cd -- "${TESTS_DIR}" && pwd -P)" || exit 1
readonly TESTS_DIR
for cmd in 'mktemp' 'stat'; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    printf 'run.sh: error: required command not found: %s\n' "${cmd}" >&2
    exit 1
  fi
done
WORK="$(mktemp -d -- "${TMPDIR:-/var/tmp}/spf-grabber-tests.XXXXXXXXXX")" || exit 1
readonly WORK
###
# Remove the work directory.
# Globals:
#   WORK - Read.
# Arguments:
#   None
cleanup() { rm -rf -- "${WORK}"; }

###
# Clean up after a signal, then end the run with that signal.
# Arguments:
#   $1 - Signal name.
#   $2 - Exit status where the signal cannot end the run.
exit_on_signal() {
  trap - EXIT HUP INT TERM
  cleanup
  kill -s "${1}" "$$"
  exit "${2}"
}
trap cleanup EXIT
trap 'exit_on_signal HUP 129' HUP
trap 'exit_on_signal INT 130' INT
trap 'exit_on_signal TERM 143' TERM
# The tests run the script under its installed name, which its messages carry.
mkdir -- "${WORK}/install" || exit 1
ln -s -- "${TESTS_DIR%/*}/spf-grabber.sh" "${WORK}/install/spf-grabber" || exit 1
readonly TOOL="${WORK}/install/spf-grabber"
readonly OUT_DIR="${WORK}/out"
real_chmod="$(command -v chmod)" || exit 1
real_cp="$(command -v cp)" || exit 1
real_mktemp="$(command -v mktemp)" || exit 1
# shellcheck disable=SC2034 # used by the case files
readonly REAL_CHMOD="${real_chmod}" REAL_CP="${real_cp}" REAL_MKTEMP="${real_mktemp}"
# Temporary files of spf-grabber go below WORK, so that end() finds leftovers.
export TMPDIR="${WORK}/tmp"
export SPF_GRABBER_DIG="${TESTS_DIR}/fake-dig"
export FAKE_DIG_ZONE="${WORK}/zone" FAKE_DIG_LOG="${WORK}/queries" FAKE_DIG_ARGS="${WORK}/args"

count='0' failed='0' name='' problems='' rc='0' out='' err='' ret=''

###
# Start a test: reset the zone fixture, the query logs, the output directory
# and TMPDIR.
# Globals:
#   name, problems, rc, out, err - Set.
#   FAKE_DIG_ZONE, FAKE_DIG_LOG, FAKE_DIG_ARGS, OUT_DIR, TMPDIR - Emptied.
# Arguments:
#   $1 - Test name.
begin() {
  name="${1}" problems='' rc='0' out='' err=''
  : >"${FAKE_DIG_ZONE}"
  : >"${FAKE_DIG_LOG}"
  : >"${FAKE_DIG_ARGS}"
  rm -rf -- "${OUT_DIR:?}" "${WORK:?}/bin" "${TMPDIR:?}"
  mkdir -- "${OUT_DIR}" "${WORK}/bin" "${TMPDIR}"
}

###
# Report the result of the current test, after checking that it left no
# temporary files.
# Globals:
#   count, failed - Increased.
#   name, problems, err, TMPDIR - Read.
# Arguments:
#   None
# Outputs:
#   One result line, for a failure followed by details and standard error.
end() {
  local -a left=("${TMPDIR}"/*)
  if [ "${#left[@]}" -gt 0 ]; then problem "files left in TMPDIR: ${left[*]##*/}"; fi
  count="$((count + 1))"
  if [ -z "${problems}" ]; then
    printf 'ok %d - %s\n' "${count}" "${name}"
    return 0
  fi
  failed="$((failed + 1))"
  printf 'not ok %d - %s\n%s' "${count}" "${name}" "${problems}"
  if [ -n "${err}" ]; then printf '    stderr: %s\n' "${err//$'\n'/$'\n'    stderr: }"; fi
}

###
# Record a problem of the current test.
# Globals:
#   problems - Extended.
# Arguments:
#   $@ - Description.
problem() { problems+="    ${*}"$'\n'; }

###
# Append records to the zone fixture: zone reads lines from STDIN, record adds
# one TXT record for example.com.
# Globals:
#   FAKE_DIG_ZONE - Extended.
# Arguments:
#   $1 - (record) The record text, without quotes and backslashes.
zone() { cat >>"${FAKE_DIG_ZONE}"; }
record() { printf 'example.com TXT "%s"\n' "${1}" >>"${FAKE_DIG_ZONE}"; }

###
# Read a whole file.
# Globals:
#   ret - Set to the content.
# Arguments:
#   $1 - File.
slurp() {
  ret=''
  IFS= read -r -d '' ret <"${1}" || :
}

###
# Run spf-grabber.
# Globals:
#   rc, out, err - Set to the exit status, standard output and standard error.
# Arguments:
#   $@ - Arguments for spf-grabber.
run() {
  "${TOOL}" "$@" >"${WORK}/stdout" 2>"${WORK}/stderr"
  rc="$?"
  slurp "${WORK}/stdout" && out="${ret}"
  slurp "${WORK}/stderr" && err="${ret}"
}

###
# Run spf-grabber with standard error on /dev/full, where every write fails.
# Globals:
#   rc, out, err - Set to the exit status, standard output and an empty
#                  standard error.
# Arguments:
#   $@ - Arguments for spf-grabber.
run_full_stderr() {
  "${TOOL}" "$@" >"${WORK}/stdout" 2>/dev/full
  rc="$?"
  slurp "${WORK}/stdout" && out="${ret}"
  err=''
}

###
# Assertions on the last run.
# Globals:
#   rc, out, err - Read.
#   problems - Extended through problem.
# Arguments:
#   expect_rc - $1: Expected exit status.
#   expect_out - $@: Expected lines of standard output, none for empty output.
#   expect_err, expect_no_err - $@: Texts that standard error must (not) hold.
#   expect_err_count - $1: Expected number of occurrences, $2: text.
expect_rc() { if [ "${rc}" -ne "${1}" ]; then problem "exit status ${rc}, expected ${1}"; fi; }
expect_out() {
  local want=''
  if [ "$#" -gt 0 ]; then printf -v want '%s\n' "$@"; fi
  if [ "${out}" != "${want}" ]; then
    problem "standard output differs"
    problem "  expected: ${want//$'\n'/ }"
    problem "  actual:   ${out//$'\n'/ }"
  fi
}
expect_err() {
  local text=''
  for text; do
    case "${err}" in *"${text}"*) ;; *) problem "standard error lacks: ${text}" ;; esac
  done
}
expect_no_err() {
  local text=''
  for text; do
    case "${err}" in *"${text}"*) problem "standard error holds: ${text}" ;; *) ;; esac
  done
}
expect_err_count() {
  local rest="${err}" n='0'
  while [ "${rest}" != "${rest#*"${2}"}" ]; do
    rest="${rest#*"${2}"}"
    n="$((n + 1))"
  done
  if [ "${n}" -ne "${1}" ]; then problem "standard error holds '${2}' ${n} times, expected ${1}"; fi
}

###
# Assertions on the queries of the last run.
# Globals:
#   FAKE_DIG_LOG - Read.
#   problems - Extended through problem.
# Arguments:
#   expect_queries - $1: Expected number, $2: query as "NAME. TYPE".
#   expect_query_count - $1: Expected number of all queries.
expect_queries() {
  local line='' n='0'
  while IFS= read -r line; do
    if [ "${line}" = "${2}" ]; then n="$((n + 1))"; fi
  done <"${FAKE_DIG_LOG}"
  if [ "${n}" -ne "${1}" ]; then problem "query '${2}' made ${n} times, expected ${1}"; fi
}
expect_query_count() {
  local -a lines=()
  mapfile -t lines <"${FAKE_DIG_LOG}"
  if [ "${#lines[@]}" -ne "${1}" ]; then problem "${#lines[@]} DNS queries, expected ${1}"; fi
}

###
# Print the inode, modification time and mode of a file.
# Arguments:
#   $1 - File.
# Outputs:
#   The three values, separated by spaces, to STDOUT.
state() { stat -c '%i %Y %a' -- "${1}"; }

###
# Assertions on files.
# Globals:
#   OUT_DIR - Read.
#   problems - Extended through problem.
# Arguments:
#   expect_file - $1: File, $@: expected lines (none for an empty file).
#   expect_files - $@: Names of all files expected in OUT_DIR.
#   expect_state - $1: File, $2: expected "inode mtime mode".
#   expect_mode - $1: File, $2: expected octal mode.
expect_file() {
  local file="${1}" want=''
  shift
  if [ "$#" -gt 0 ]; then printf -v want '%s\n' "$@"; fi
  if [ ! -f "${file}" ]; then
    problem "${file##*/} does not exist"
    return 0
  fi
  slurp "${file}"
  if [ "${ret}" != "${want}" ]; then problem "${file##*/} holds '${ret//$'\n'/ }', expected '${want//$'\n'/ }'"; fi
}
expect_files() {
  local -a have=("${OUT_DIR}"/*)
  have=("${have[@]##*/}")
  if [ "${have[*]}" != "$*" ]; then problem "files in the output directory: '${have[*]}', expected '$*'"; fi
}
expect_mode() {
  local mode=''
  mode="$(stat -c %a -- "${1}")" || mode='?'
  if [ "${mode}" != "${2}" ]; then problem "${1##*/} has mode ${mode}, expected ${2}"; fi
}
expect_state() {
  local now=''
  now="$(state "${1}")"
  if [ "${now}" != "${2}" ]; then problem "${1##*/}: inode, mtime and mode '${now}', expected '${2}'"; fi
}

###
# Publish the record of example.com that many tests use: one IPv4 and one IPv6
# network.
# Globals:
#   FAKE_DIG_ZONE - Extended.
# Arguments:
#   None
simple_zone() {
  record 'v=spf1 ip4:45.67.89.0/24 ip6:2a0f:1234:5678::/48 -all'
}

for case_file in "${TESTS_DIR}/cases/"*.sh; do
  # shellcheck source=/dev/null # the case files are checked on their own
  . "${case_file}"
done

printf '# %d tests, %d passed, %d failed\n' "${count}" "$((count - failed))" "${failed}"
[ "${failed}" -eq 0 ]
