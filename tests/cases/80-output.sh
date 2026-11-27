# Tests: the output file.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

begin '--output creates the file with mode 0644 regardless of the umask'
simple_zone
(
  umask 077
  run -o "${OUT_DIR}/list.txt" example.com
  printf '%s' "${rc}" >"${WORK}/rc"
)
slurp "${WORK}/rc" && rc="${ret}"
expect_rc 0
expect_file "${OUT_DIR}/list.txt" '45.67.89.0/24' '2a0f:1234:5678::/48'
expect_mode "${OUT_DIR}/list.txt" 644
expect_files 'list.txt'
end

begin '--output with a relative file name in the current directory'
simple_zone
(
  cd -- "${OUT_DIR}" || exit 1
  run -o list.txt example.com
  printf '%s' "${rc}" >"${WORK}/rc"
)
slurp "${WORK}/rc" && rc="${ret}"
expect_rc 0
expect_file "${OUT_DIR}/list.txt" '45.67.89.0/24' '2a0f:1234:5678::/48'
end

begin '--output replaces the file atomically, a reader keeps the old list'
simple_zone
printf '%s\n' '81.2.69.144' '81.2.69.145' >"${OUT_DIR}/list.txt"
before="$(stat -c %i -- "${OUT_DIR}/list.txt")"
exec 3<"${OUT_DIR}/list.txt"
run -o "${OUT_DIR}/list.txt" example.com
IFS= read -r -d '' held <&3 || :
exec 3<&-
expect_rc 0
expect_out
if [ "${held}" != $'81.2.69.144\n81.2.69.145\n' ]; then problem "the open file changed: ${held}"; fi
after="$(stat -c %i -- "${OUT_DIR}/list.txt")"
if [ "${after}" = "${before}" ]; then problem 'the file was written in place'; fi
expect_file "${OUT_DIR}/list.txt" '45.67.89.0/24' '2a0f:1234:5678::/48'
expect_files 'list.txt'
end

begin '--output leaves an unchanged file untouched: same inode and mtime'
simple_zone
run -o "${OUT_DIR}/list.txt" example.com
touch -d '2001-02-03 04:05:06' -- "${OUT_DIR}/list.txt"
before="$(state "${OUT_DIR}/list.txt")"
run -o "${OUT_DIR}/list.txt" -v example.com
expect_rc 0
expect_state "${OUT_DIR}/list.txt" "${before}"
expect_err 'list.txt: unchanged'
expect_files 'list.txt'
end

begin '--output with --mode on an unchanged file sets the mode, keeps the mtime'
simple_zone
run -o "${OUT_DIR}/list.txt" example.com
touch -d '2001-02-03 04:05:06' -- "${OUT_DIR}/list.txt"
before="$(state "${OUT_DIR}/list.txt")"
run -o "${OUT_DIR}/list.txt" --mode 0600 example.com
expect_rc 0
expect_state "${OUT_DIR}/list.txt" "${before% *} 600"
end

begin '--output keeps the old file on exit status 1'
record 'v=spf1 ip4:45.67.89.4 +all'
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
touch -d '2001-02-03 04:05:06' -- "${OUT_DIR}/list.txt"
before="$(state "${OUT_DIR}/list.txt")"
run -o "${OUT_DIR}/list.txt" example.com
expect_rc 1
expect_state "${OUT_DIR}/list.txt" "${before}"
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
end

begin '--output keeps the old file when the list is shorter than --min-entries'
record 'v=spf1 ip4:45.67.89.4 -all'
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
run -o "${OUT_DIR}/list.txt" --min-entries 2 example.com
expect_rc 1
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
end

begin '--output keeps the old file on exit status 4'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 include:_spf.example.net -all"
_spf.example.net TXT !TIMEOUT
EOF
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
touch -d '2001-02-03 04:05:06' -- "${OUT_DIR}/list.txt"
before="$(state "${OUT_DIR}/list.txt")"
run -o "${OUT_DIR}/list.txt" example.com
expect_rc 4
expect_state "${OUT_DIR}/list.txt" "${before}"
expect_files 'list.txt'
end

begin '--mode sets the mode of a new file'
simple_zone
run -o "${OUT_DIR}/list.txt" --mode 0640 example.com
expect_rc 0
expect_mode "${OUT_DIR}/list.txt" 640
end

begin '--output keeps the mode of an existing file unless --mode is given'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
"${REAL_CHMOD}" 0604 -- "${OUT_DIR}/list.txt"
run -o "${OUT_DIR}/list.txt" example.com
expect_rc 0
expect_mode "${OUT_DIR}/list.txt" 604
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
run -o "${OUT_DIR}/list.txt" --mode=644 example.com
expect_rc 0
expect_mode "${OUT_DIR}/list.txt" 644
end

begin '--output updates a read-only file and keeps it read-only'
simple_zone
for mode in 444 440 400; do
  printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
  "${REAL_CHMOD}" "0${mode}" -- "${OUT_DIR}/list.txt"
  run -o "${OUT_DIR}/list.txt" example.com
  expect_rc 0
  expect_mode "${OUT_DIR}/list.txt" "${mode}"
  expect_file "${OUT_DIR}/list.txt" '45.67.89.0/24' '2a0f:1234:5678::/48'
  rm -f -- "${OUT_DIR}/list.txt"
done
end

begin '--output keeps the group of an existing file, also with --mode'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
# Only a user in a second group can give the file another group.
ids="$(id -G)" || ids=''
read -r -a groups <<<"${ids}"
group="${groups[0]}"
if [ "${#groups[@]}" -gt 1 ]; then group="${groups[1]}"; fi
chgrp -- "${group}" "${OUT_DIR}/list.txt"
run -o "${OUT_DIR}/list.txt" --mode 0640 example.com
expect_rc 0
expect_mode "${OUT_DIR}/list.txt" 640
now="$(stat -c %g -- "${OUT_DIR}/list.txt")"
if [ "${now}" != "${group}" ]; then problem "the group changed to ${now}, expected ${group}"; fi
end

begin '--output writes an empty file for an empty list with --min-entries 0'
record 'v=spf1'
run -o "${OUT_DIR}/list.txt" --min-entries 0 example.com
expect_rc 0
expect_file "${OUT_DIR}/list.txt"
end

begin '--output: a missing directory is exit status 1 before any DNS query'
simple_zone
run -o "${OUT_DIR}/missing/list.txt" example.com
expect_rc 1
expect_err "the output directory '${OUT_DIR}/missing' does not exist"
expect_query_count 0
end

begin '--output: an unwritable directory is exit status 1 before any DNS query'
simple_zone
mkdir -- "${OUT_DIR}/ro"
"${REAL_CHMOD}" 0555 -- "${OUT_DIR}/ro"
run -o "${OUT_DIR}/ro/list.txt" example.com
"${REAL_CHMOD}" 0755 -- "${OUT_DIR}/ro"
expect_rc 1
expect_err "the output directory '${OUT_DIR}/ro' is not writable"
expect_query_count 0
end

begin '--output: an unreadable existing file without --mode is exit status 1 before any DNS query'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
"${REAL_CHMOD}" 0200 -- "${OUT_DIR}/list.txt"
run -o "${OUT_DIR}/list.txt" example.com
expect_rc 1
expect_err "cannot read the output '${OUT_DIR}/list.txt' to keep its mode; make it readable or give --mode"
expect_query_count 0
run -o "${OUT_DIR}/list.txt" --mode 0644 example.com
expect_rc 0
expect_mode "${OUT_DIR}/list.txt" 644
expect_file "${OUT_DIR}/list.txt" '45.67.89.0/24' '2a0f:1234:5678::/48'
end

begin '--output: a name too long for the temporary file is exit status 1 before any DNS query'
simple_zone
name_max="$(getconf NAME_MAX "${OUT_DIR}")"
case "${name_max}" in
  [1-9]*)
    # The temporary file's name, .NAME. and ten characters, is 12 bytes longer.
    printf -v long '%*s' "$((name_max - 11))" ''
    long="${long// /a}"
    run -o "${OUT_DIR}/${long}" example.com
    expect_rc 1
    expect_err "cannot create a temporary file in '${OUT_DIR}'"
    expect_query_count 0
    expect_files ''
    run -o "${OUT_DIR}/${long:1}" example.com
    expect_rc 0
    expect_files "${long:1}"
    ;;
  *) problem "getconf NAME_MAX printed '${name_max}'" ;;
esac
end

begin '--output: an inherited noclobber does not stop the write'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
env SHELLOPTS=noclobber "${TOOL}" -o "${OUT_DIR}/list.txt" example.com >"${WORK}/stdout" 2>"${WORK}/stderr"
# shellcheck disable=SC2034 # read by expect_rc in tests/run.sh
rc="$?"
expect_rc 0
expect_file "${OUT_DIR}/list.txt" '45.67.89.0/24' '2a0f:1234:5678::/48'
expect_files 'list.txt'
end

begin '--output: a directory or a symbolic link is not replaced'
simple_zone
mkdir -- "${OUT_DIR}/dir"
printf '%s\n' 'old' >"${OUT_DIR}/target"
ln -s -- target "${OUT_DIR}/link"
run -o "${OUT_DIR}/dir" example.com
expect_rc 1
expect_err "the output '${OUT_DIR}/dir' is not a regular file"
run -o "${OUT_DIR}/link" example.com
expect_rc 1
expect_err "the output '${OUT_DIR}/link' is not a regular file"
expect_file "${OUT_DIR}/target" 'old'
if [ ! -L "${OUT_DIR}/link" ]; then problem 'the link was replaced'; fi
expect_query_count 0
expect_files 'dir link target'
end

begin '--output: a failing rename leaves no temporary file and keeps the old file'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
cat >"${WORK}/bin/mv" <<'EOF'
#!/usr/bin/env bash
# Stand-in for mv: every rename fails, with an error message like mv's.
set -u
printf "mv: cannot move '%s' to '%s': Permission denied\n" "${@: -2:1}" "${@: -1}" >&2
exit 1
EOF
"${REAL_CHMOD}" 0755 -- "${WORK}/bin/mv"
PATH="${WORK}/bin:${PATH}" run -o "${OUT_DIR}/list.txt" example.com
expect_rc 1
expect_err "cannot rename '${OUT_DIR}/.list.txt."
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
end

begin '--output: a signal while the temporary file exists removes it'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
cat >"${WORK}/bin/cp" <<EOF
#!/usr/bin/env bash
# Stand-in for cp: waits until the test releases it, then runs the real cp.
set -u
: >"${WORK}/cp-started"
while [ ! -e "${WORK}/cp-release" ]; do sleep 0.05; done
exec "${REAL_CP}" "\$@"
EOF
"${REAL_CHMOD}" 0755 -- "${WORK}/bin/cp"
rm -f -- "${WORK}/cp-started" "${WORK}/cp-release"
PATH="${WORK}/bin:${PATH}" "${TOOL}" -o "${OUT_DIR}/list.txt" example.com >"${WORK}/stdout" 2>"${WORK}/stderr" &
pid="$!"
for ((n = 0; n < 200; n++)); do
  if [ -e "${WORK}/cp-started" ]; then break; fi
  sleep 0.05
done
during=("${OUT_DIR}"/*)
kill -TERM "${pid}"
: >"${WORK}/cp-release"
wait "${pid}"
rc="$?"
expect_rc 143
if [ "${#during[@]}" -ne 2 ]; then problem "no temporary file while cp ran: ${during[*]##*/}"; fi
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
end

begin '--output: a SIGKILL during a DNS query leaves no temporary file'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
cat >"${WORK}/bin/dig" <<EOF
#!/usr/bin/env bash
# Stand-in for dig: records its process ID, waits until the test releases it,
# then fails like dig without a reply.
set -u
printf '%s\n' "\$\$" >"${WORK}/dig-started"
while [ ! -e "${WORK}/dig-release" ]; do sleep 0.05; done
exit 9
EOF
"${REAL_CHMOD}" 0755 -- "${WORK}/bin/dig"
rm -f -- "${WORK}/dig-started" "${WORK}/dig-release"
SPF_GRABBER_DIG="${WORK}/bin/dig" "${TOOL}" -o "${OUT_DIR}/list.txt" example.com \
  >"${WORK}/stdout" 2>"${WORK}/stderr" &
pid="$!"
for ((n = 0; n < 200; n++)); do
  if [ -s "${WORK}/dig-started" ]; then break; fi
  sleep 0.05
done
kill -KILL "${pid}"
# 2>/dev/null: no job report of Bash's own for the killed process
wait "${pid}" 2>/dev/null
rc="$?"
dig_pid=''
if [ -s "${WORK}/dig-started" ]; then read -r dig_pid <"${WORK}/dig-started"; fi
: >"${WORK}/dig-release"
# The stand-in outlives the killed script; it must end before the next test.
for ((n = 0; n < 200; n++)); do
  if [ -z "${dig_pid}" ] || ! kill -0 "${dig_pid}" 2>/dev/null; then break; fi
  sleep 0.05
done
expect_rc 137
if [ -z "${dig_pid}" ]; then problem 'the dig stand-in did not start'; fi
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
end

begin '--output: no temporary file remains after success, unchanged list and failure'
simple_zone
run -o "${OUT_DIR}/list.txt" example.com
expect_files 'list.txt'
run -o "${OUT_DIR}/list.txt" example.com
expect_files 'list.txt'
run -o "${OUT_DIR}/list.txt" example.net
expect_rc 1
expect_files 'list.txt'
end

begin '--output: a temporary file that cannot be created for the write keeps the old file'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
cat >"${WORK}/bin/mktemp" <<EOF
#!/usr/bin/env bash
# Stand-in for mktemp: the first call, the check before the DNS queries, runs
# the real mktemp; every later call fails like mktemp on a full file system.
set -u
if [ ! -e "${WORK}/mktemp-called" ]; then
  : >"${WORK}/mktemp-called"
  exec "${REAL_MKTEMP}" "\$@"
fi
printf 'mktemp: failed to create file via template %s: No space left on device\n' "\${2:-}" >&2
exit 1
EOF
"${REAL_CHMOD}" 0755 -- "${WORK}/bin/mktemp"
rm -f -- "${WORK}/mktemp-called"
PATH="${WORK}/bin:${PATH}" run -o "${OUT_DIR}/list.txt" example.com
expect_rc 1
expect_err "cannot create a temporary file in '${OUT_DIR}'"
expect_queries 1 'example.com. TXT'
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
end

begin '--output: a failed write of the temporary file keeps the old file'
simple_zone
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
cat >"${WORK}/bin/mktemp" <<EOF
#!/usr/bin/env bash
# Stand-in for mktemp: the temporary file of the output is a link to /dev/full,
# where every write fails; every other call runs the real mktemp.
set -u
case "\${2:-}" in
  *'/.list.txt.'*)
    f="\${2%XXXXXXXXXX}full"
    ln -s -- /dev/full "\${f}" && printf '%s\\n' "\${f}"
    ;;
  *) exec "${REAL_MKTEMP}" "\$@" ;;
esac
EOF
"${REAL_CHMOD}" 0755 -- "${WORK}/bin/mktemp"
PATH="${WORK}/bin:${PATH}" run -o "${OUT_DIR}/list.txt" example.com
expect_rc 1
expect_err "cannot write '${OUT_DIR}/.list.txt.full'"
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
# A new file gets no copy of an old one, so the content write itself fails.
rm -f -- "${OUT_DIR}/list.txt"
PATH="${WORK}/bin:${PATH}" run -o "${OUT_DIR}/list.txt" example.com
expect_rc 1
expect_err "cannot write '${OUT_DIR}/.list.txt.full'"
expect_no_err 'printf'
expect_files ''
end
