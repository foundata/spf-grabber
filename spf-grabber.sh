#!/usr/bin/env bash
# Bash required for: arrays, associative arrays, extended globs, case conversion
#
# Resolve the SPF policies (RFC 7208) of mail domains and print the IPv4 and
# IPv6 networks they authorize as a validated, normalized, deduplicated and
# sorted list for firewall aliases and mail software allowlists.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# The version check comes first and uses syntax that other shells can parse.
if [ -z "${BASH_VERSION:-}" ]; then
  printf '%s: error: %s\n' "${0##*/}" 'Bash 4.4 or newer is required' >&2
  exit 1
fi
if [ "${BASH_VERSINFO[0]}" -lt 4 ] \
  || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; }; then
  printf '%s: error: Bash 4.4 or newer is required, not %s\n' "${0##*/}" "${BASH_VERSION}" >&2
  exit 1
fi

# --- BOILERPLATE START v2.0.0 ---
# Consistent environment for predictable tool and shell behavior
export PATH="${PATH:-/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin}"
# C.UTF-8 where it exists, C otherwise: both sort by code point, keep [a-z] to
# ASCII and print untranslated messages. "locale charmap" succeeds for missing
# locales too, so only the charmap it prints proves that a locale exists.
LC_ALL='C'
if command -v locale >/dev/null 2>&1; then
  for locale_candidate in 'C.UTF-8' 'C.utf8'; do
    if [ "$(LC_ALL="${locale_candidate}" locale charmap 2>/dev/null || true)" = 'UTF-8' ]; then
      LC_ALL="${locale_candidate}"
      break
    fi
  done
  unset locale_candidate
fi
export LC_ALL
unset LANGUAGE # GNU gettext reads it before LC_ALL
set -u         # no uninitialized variables
# shellcheck disable=SC3040 # pipefail is only switched off where the shell has it
set -o 2>/dev/null | grep -Fq 'pipefail' && set +o pipefail # same pipeline status in every shell

# Configure msg() messages (override via the environment or by assignment in the
# script; an assignment before a single msg call persists in some shells)
: "${DEBUG:=0}"          # 1: Print debug messages. Any other value: no debug messages.
: "${MSG_TIMESTAMP:=0}"  # 0: No timestamp (TS) prefix. 1: Unix TS. 2: ISO 8601 TS.
: "${MSG_SCRIPTNAME:=1}" # 1: Script name prefix. 0: No script name prefix.

# Formatting codes for messages on STDERR: ANSI if STDERR is a terminal, NO_COLOR
# is empty and TERM is set and not "dumb"; empty otherwise.
if [ -t 2 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != 'dumb' ]; then
  x1b="$(printf '\033')" # escape byte (0x1b) (shown as ^[ in most editors)
  # terminfo|termcap comments for reference; alternative for ancient systems:
  # FMT_FOO="$(tput terminfo_foo 2>/dev/null || tput termcap_foo 2>/dev/null)"
  FMT_RESET="${x1b}(B${x1b}[m" # sgr0|me (G0 charset/US-ASCII, attributes reset)
  FMT_BOLD="${x1b}[1m"         # bold|md
  FMT_UL="${x1b}[4m"           # smul|us
  FMT_SO="${x1b}[7m"           # smso|so (standout, reverse video)
  FMT_RED="${x1b}[31m"         # setaf N|AF N (1=red)
  FMT_GREEN="${x1b}[32m"       # setaf N|AF N (2=green)
  FMT_YELLOW="${x1b}[33m"      # setaf N|AF N (3=yellow)
  FMT_BLUE="${x1b}[34m"        # setaf N|AF N (4=blue)
  unset x1b
else
  FMT_RESET='' FMT_BOLD='' FMT_UL='' FMT_SO='' FMT_RED='' FMT_GREEN='' FMT_YELLOW='' FMT_BLUE=''
fi
# shellcheck disable=SC2034 # boilerplate variables, needed but may be unused
readonly FMT_RESET FMT_BOLD FMT_UL FMT_SO FMT_RED FMT_GREEN FMT_YELLOW FMT_BLUE

###
# Print a formatted message to STDERR. STDOUT stays free for the script's data.
# Options:
#   -e, --error     Error message (label "error:", bold red).
#   -w, --warning   Warning message (label "warning:", bold yellow).
#   -s, --success   Success message (bold green).
#   -i, --info      Info message (bold blue).
#   -d, --debug     Debug message (label "debug:", standout), only if DEBUG=1.
# Globals:
#   DEBUG          - 1 enables -d/--debug messages.
#   MSG_TIMESTAMP  - 1: Unix timestamp as first prefix.
#                    2: ISO 8601 timestamp as first prefix.
#   MSG_SCRIPTNAME - 0 disables the script name prefix.
#   FMT_*          - Read.
# Arguments:
#   $1 - Optional flag (see "Options").
#   $@ - Message to print.
# Outputs:
#   The message to STDERR, e.g. "myscript: error: cannot read 'foo.conf'".
# Returns:
#   0, also if STDERR is closed or full. A broken pipe on STDERR still ends
#   the script with SIGPIPE.
# shellcheck disable=SC2329 # boilerplate helper, may be unused
msg() {
  local _msg_color='' _msg_label='' _msg_prefix=''
  case "${1:-}" in
    '-e' | '--error')
      _msg_color="${FMT_BOLD}${FMT_RED}"
      _msg_label='error: '
      ;;
    '-w' | '--warning')
      _msg_color="${FMT_BOLD}${FMT_YELLOW}"
      _msg_label='warning: '
      ;;
    '-s' | '--success')
      _msg_color="${FMT_BOLD}${FMT_GREEN}"
      ;;
    '-i' | '--info')
      _msg_color="${FMT_BOLD}${FMT_BLUE}"
      ;;
    '-d' | '--dbg' | '--debug')
      [ "${DEBUG:-0}" = '1' ] || return 0
      _msg_color="${FMT_SO}"
      _msg_label='debug: '
      ;;
    *) false ;;
  esac && shift
  case "${MSG_TIMESTAMP:-0}" in
    '1') _msg_prefix="[$(date '+%s')] " ;;                  # non-POSIX but widely available: %s
    '2') _msg_prefix="[$(date '+%Y-%m-%dT%H:%M:%S%z')] " ;; # non-POSIX but widely available: %z
    *) ;;
  esac
  case "${MSG_SCRIPTNAME:-1}" in
    '0') ;;
    *) _msg_prefix="${_msg_prefix}${0##*/}: " ;;
  esac
  # A closed or full STDERR must not turn the message into the caller's failure
  printf '%s%s%s%s%s\n' "${_msg_color}" "${_msg_prefix}" "${_msg_label}" "$*" "${FMT_RESET}" >&2 || true
}

###
# Manage cleanup commands on exit/interrupt (LIFO order). Every push sets the
# traps, replacing the script's own EXIT, HUP, INT and TERM traps: EXIT runs
# the stack; HUP, INT and TERM run it and then end the script with the same
# signal, so that callers see it. Where the signal cannot end the script (PID 1
# in a container; oksh and zsh deliver it only after the trap), the script
# exits with 129, 130 or 143 (128 + signal number) instead.
# Globals:
#   _trap_stack - Newline-separated list of commands (newest first).
#                 Modified by push/pop/run operations.
# Arguments:
#   $1      - Action: push (add to stack), pop (remove last (no execute)),
#             or run (execute all & clear).
#   $2      - Command to register (required for push). It runs in the current
#             shell when the stack runs: single-quote it to use the values that
#             global variables have then, and expand function-local values at
#             push time. Under set -u, an unset variable in a command ends the
#             stack; use ${var:-} where a variable may be unset.
# Outputs:
#   A usage message to STDERR on invalid usage.
# Returns:
#   0 on success, 1 on invalid usage.
# Example:
#   tmp_dir="$(mktemp -d)" || exit 1
#   trap_stack push 'rm -rf -- "${tmp_dir}"'
#   trap_stack pop
#   trap_stack run
_trap_stack=''
# shellcheck disable=SC2329 # boilerplate helper, may be unused
trap_stack() {
  case "${1:-}" in
    'push')
      if [ -z "${2:-}" ]; then
        msg -e 'usage: trap_stack push <command>'
        return 1
      fi
      # line break is needed (stack delimiter)
      _trap_stack="${2}${_trap_stack:+
${_trap_stack}}"
      trap 'trap_stack run' EXIT
      trap 'trap_stack run; kill -s HUP "$$"; exit 129' HUP
      trap 'trap_stack run; kill -s INT "$$"; exit 130' INT
      trap 'trap_stack run; kill -s TERM "$$"; exit 143' TERM
      ;;
    'pop')
      _trap_stack="$(printf '%s\n' "${_trap_stack}" | tail -n +2)"
      if [ -z "${_trap_stack}" ]; then
        trap - EXIT HUP INT TERM
      fi
      ;;
    'run')
      while [ -n "${_trap_stack}" ]; do
        eval "$(printf '%s\n' "${_trap_stack}" | head -n 1)" || true
        _trap_stack="$(printf '%s\n' "${_trap_stack}" | tail -n +2)"
      done
      # the signal traps' kill needs the default action
      trap - EXIT HUP INT TERM
      ;;
    *)
      msg -e 'usage: trap_stack push|pop|run [cmd]'
      return 1
      ;;
  esac
}

###
# Check if commands are available.
# Options:
#   -r  Required mode: exit with error if any command is missing.
# Arguments:
#   $@ - Command names to check. A name that starts with "-" counts as missing.
# Outputs:
#   An error message to STDERR for a missing command in required mode.
# Returns:
#   0 if all commands exist.
#   1 if any missing (or exit 1 if -r is set).
# shellcheck disable=SC2329 # boilerplate helper, may be unused
check_cmd() {
  local _check_cmd_required='0' _check_cmd_name=''
  if [ "${1:-}" = '-r' ]; then
    _check_cmd_required='1'
    shift
  fi
  for _check_cmd_name in "$@"; do
    # A name that starts with "-" would be an option to command -v (and
    # checkbashisms rejects "command -v --"); no command has such a name.
    case "${_check_cmd_name}" in
      -*) ;;
      *) command -v "${_check_cmd_name}" >/dev/null 2>&1 && continue ;;
    esac
    [ "${_check_cmd_required}" = '1' ] || return 1
    msg -e "required command not found: ${_check_cmd_name}"
    exit 1
  done
  return 0
}

###
# Run a command that should never fail. If the command fails, print an error
# and exit immediately.
# Arguments:
#   $@ - Command and arguments to execute.
# Outputs:
#   Error message to STDERR on failure.
# Returns:
#   0 on success. Exits with the command's exit status on failure.
# shellcheck disable=SC2329 # boilerplate helper, may be unused
ensure() {
  local _ensure_status='0'
  "$@"
  _ensure_status="$?"
  if [ "${_ensure_status}" -ne 0 ]; then
    msg -e "command failed (exit status ${_ensure_status}): $*"
    exit "${_ensure_status}"
  fi
  return 0
}

# Convenience wrappers (see the used functions for documentation)
# shellcheck disable=SC2329 # boilerplate helper, may be unused
require_cmd() { check_cmd -r "$@"; }
# --- BOILERPLATE END v2.0.0 ---

# The C locale gives case conversion, patterns and sort plain byte semantics,
# which is what host names, addresses and the hex sort keys need.
export LC_ALL='C'
# The message format does not depend on the environment.
MSG_TIMESTAMP='0' MSG_SCRIPTNAME='1'
shopt -s extglob

readonly VERSION='2.0.0'
readonly PROG='spf-grabber'
readonly RFC_LOOKUPS='10' RFC_VOIDS='2' RFC_MX_NAMES='10' HARD_LOOKUPS='100' HARD_MX_NAMES='100' MAX_DEPTH='20'
readonly HARD_NETS='10000'
# Sort keys of 0.0.0.0/0 and ::/0
readonly ALL4='400000000/000' ALL6='600000000000000000000000000000000/000'
readonly -a NON_GLOBAL4=('0.0.0.0/8' '10.0.0.0/8' '100.64.0.0/10' '127.0.0.0/8'
  '169.254.0.0/16' '172.16.0.0/12' '192.0.0.0/24' '192.0.2.0/24' '192.168.0.0/16'
  '198.18.0.0/15' '198.51.100.0/24' '203.0.113.0/24' '224.0.0.0/3')
# Inside 2000::/3, but documentation (RFC 3849, RFC 9637) or benchmarking
# (RFC 5180) space; everything outside 2000::/3 is non-global as well
readonly -a NON_GLOBAL6=('2001:db8::/32' '3fff::/20' '2001:2::/48')
readonly -a HEX_BITS=('0000' '0001' '0010' '0011' '0100' '0101' '0110' '0111'
  '1000' '1001' '1010' '1011' '1100' '1101' '1110' '1111')

# Options
opt_output='' opt_mode='' opt_family='' opt_ipv4='0' opt_ipv6='0' opt_cidr='0'
opt_collapse='0' opt_non_global='0' opt_min4='8' opt_min6='16' opt_total4='' opt_total6='' opt_min_entries='1'
opt_keep_going='0' opt_strict='0' opt_resolver='' opt_timeout='5' opt_tries='3'
opt_quiet='0' opt_verbose='0'

# Run state
dig_bin='' dig_pid='' tmp_file='' out_dir='' out_base=''
domains=() domain_args=() domain_files=() result=() ng4=() ng6=()
declare -A domain_seen=() all_nets=() dns_cache=() dns_void=() net_texts=()

# State of the domain given by the user that is being evaluated. u_fam holds
# the address families that the term being evaluated applies to: 46, 4 or 6.
# u_neg is 1 while a record is read as the target of an include that does not
# pass: what it passes only excludes networks of an outer record.
u_domain='' u_fam='46' u_neg='0' u_lookups='0' u_lookups4='0' u_lookups6='0' u_void4='0' u_void6='0' u_mx_names='0'
u_warn_lookups4='0' u_warn_lookups6='0' u_warn_void4='0' u_warn_void6='0' u_warn_broader='0' u_warn_lack='0'
declare -A u_stack=() u_done=() u_done_set=()
# Index of the exclusions of a record; spf_eval shadows it for each record.
declare -A ex_exact=() ex_inner=()

# Results of helper functions
ret='' macro_out='' macro_v='0' ip6=() dns_rr=() dns_isvoid='0'
net_key='' net_text='' net_len='0' net_cleared='0' net_nonglobal='0'
t_kind='' t_pass='1' t_name='' t_addr='' t_len4='' t_len6='' t_end='0' t_missing='' t_extra=''
t_set=() eval_set=() eval_missing='' eval_extra='' excl_missing='' excl_extra=''

###
# Print an error, a warning (unless --quiet) or an info line (with --verbose)
# through msg. fail returns 1 after the error; die takes an exit status first
# and exits.
# Globals:
#   opt_quiet, opt_verbose - Read.
# Arguments:
#   $@ - Message; for die, $1 is the exit status and the rest the message.
# Outputs:
#   Writes the message to STDERR.
# Returns:
#   err, warn and info 0, also if STDERR is closed or full.
err() { msg -e "$*"; }
fail() {
  err "$@"
  return 1
}
die() {
  err "${@:2}"
  exit "${1}"
}
warn() { if [ "${opt_quiet}" -eq 0 ]; then msg -w "$*"; fi; }
info() { if [ "${opt_verbose}" -eq 1 ]; then msg -i "info: $*"; fi; }

###
# Report a usage error and exit with status 2.
# Arguments:
#   $@ - Message.
# Outputs:
#   Writes the message and a pointer to --help to STDERR, both naming the
#   command as it was run.
usage_error() {
  err "$*; try '${0##*/} --help' for more information"
  exit 2
}

###
# Print the help text.
# Arguments:
#   None
# Outputs:
#   Writes the help text to STDOUT.
print_help() {
  cat <<'EOF'
Usage: spf-grabber [OPTION]... [DOMAIN]...
Print the IPv4 and IPv6 networks that the SPF policies (RFC 7208) of the given
mail domains authorize: one network per line, validated, normalized,
deduplicated and sorted, IPv4 before IPv6.

  -f, --domains-file FILE   Read more domains from FILE, one per line; blank
                            lines and text after '#' are ignored; '-' reads
                            standard input. May be given more than once.
  -o, --output FILE         Write the list to FILE instead of standard output,
                            atomically; an unchanged list leaves the content
                            and modification time of FILE as they are.
      --mode MODE           Octal permission bits for the output file, also an
                            existing one (default: 0644 for a new file, the
                            current mode for an existing one). Needs --output.
  -4, --ipv4-only           Evaluate the policies for IPv4 senders only and
                            print IPv4 networks.
  -6, --ipv6-only           Evaluate the policies for IPv6 senders only and
                            print IPv6 networks.
      --cidr                Always print a prefix length, also for single
                            addresses (/32, /128). Default: single addresses
                            are printed bare.
      --collapse            Drop networks that another listed network of the
                            same family covers completely.
      --allow-non-global    Keep networks outside global unicast space.
      --min-prefix4 BITS    Refuse IPv4 networks shorter than /BITS (default 8).
      --min-prefix6 BITS    Refuse IPv6 networks shorter than /BITS (default 16).
      --max-total4 BITS     Fail when the IPv4 networks together cover more
                            addresses than one /BITS network (default 6, or
                            two less than --min-prefix4 if that is smaller).
      --max-total6 BITS     Fail when the IPv6 networks together cover more
                            addresses than one /BITS network (default 14, or
                            two less than --min-prefix6 if that is smaller).
      --min-entries N       Fail when the final list has fewer than N entries
                            (default 1; 0 allows an empty list).
  -k, --keep-going          Skip domains whose policy fails permanently
                            instead of failing the whole run.
      --strict              Treat RFC 7208 processing-limit violations, and
                            passing terms whose senders cannot be listed, such
                            as ptr, as permanent failures instead of warnings.
  -r, --resolver ADDRESS    Query this DNS server instead of the system
                            resolver.
      --timeout SECONDS     Timeout of each attempt of a query (default 5).
      --tries N             Attempts per query (default 3).
  -q, --quiet               Suppress warnings.
  -v, --verbose             Trace lookups and the origin of every network on
                            standard error.
  -h, --help                Show help and exit.
  -V, --version             Show the version and exit.

Environment:
  SPF_GRABBER_DIG           The dig executable to run (default: dig in PATH).
  NO_COLOR                  A non-empty value turns off colored messages.

Exit status:
  0  Success.
  1  A domain's policy failed permanently, or the result violates a guard;
     nothing was written.
  2  Usage error.
  3  --keep-going skipped at least one domain; the list was written.
  4  A DNS query failed temporarily; nothing was written.
EOF
}

###
# Check a decimal number without leading zeros against a range.
# Arguments:
#   $1 - Value.
#   $2 - Minimum.
#   $3 - Maximum.
# Returns:
#   0 if the value is such a number within the range, else 1.
is_decimal() {
  case "${1}" in [0-9] | [1-9]+([0-9])) ;; *) return 1 ;; esac
  [ "${#1}" -le 9 ] && [ "${1}" -ge "${2}" ] && [ "${1}" -le "${3}" ]
}

###
# Check an ASCII host name without trailing dot: labels of letters, digits,
# hyphen and underscore, 1 to 63 characters each, 253 in total.
# Arguments:
#   $1 - Name.
# Returns:
#   0 if the name is valid, else 1.
is_hostname() {
  local label=''
  local -a labels=()
  case "${1}" in '' | *[!A-Za-z0-9_.-]* | .* | *. | *..*) return 1 ;; *) ;; esac
  [ "${#1}" -le 253 ] || return 1
  IFS='.' read -r -a labels <<<"${1}"
  for label in "${labels[@]}"; do [ "${#label}" -le 63 ] || return 1; done
}

###
# Parse a dotted-quad IPv4 address with decimal octets without leading zeros.
# Globals:
#   ret - Set to the address as integer.
# Arguments:
#   $1 - Address.
# Returns:
#   0 if the address is valid, else 1.
ipv4_parse() {
  local octet=''
  local -a octets=()
  case "${1}" in *[!0-9.]* | .* | *. | *..*) return 1 ;; *) ;; esac
  IFS='.' read -r -a octets <<<"${1}"
  [ "${#octets[@]}" -eq 4 ] || return 1
  for octet in "${octets[@]}"; do
    case "${octet}" in [0-9] | [1-9][0-9] | 1[0-9][0-9] | 2[0-4][0-9] | 25[0-5]) ;; *) return 1 ;; esac
  done
  ret="$(((octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3]))"
}

###
# Parse an IPv6 address in a text form of RFC 4291 section 2.2: eight groups
# of one to four hex digits, at most one '::' for one or more zero groups, and
# optionally a dotted-quad tail for the last two groups.
# Globals:
#   ip6 - Set to the eight 16-bit groups as integers.
#   ret - Modified for a dotted-quad tail.
# Arguments:
#   $1 - Address.
# Returns:
#   0 if the address is valid, else 1.
ipv6_parse() {
  local addr="${1}" head='' tail='' colons='' fill='0' n='0' group=''
  local -a groups=()
  case "${addr}" in '' | *[!0-9A-Fa-f:.]* | *:::* | *::*::* | :[!:]* | *[!:]:) return 1 ;; *) ;; esac
  tail="${addr##*:}"
  if [ "${tail}" != "${tail#*.}" ]; then
    ipv4_parse "${tail}" || return 1
    printf -v tail '%x:%x' "$((ret >> 16))" "$((ret & 65535))"
    addr="${addr%:*}:${tail}"
  fi
  case "${addr}" in *.*) return 1 ;; *::*) ;; *) n='8' ;; esac
  if [ "${n}" -eq 0 ]; then
    head="${addr%%::*}" tail="${addr#*::}"
    colons="${head//[!:]/}${tail//[!:]/}"
    n="$((${#colons} + (${#head} > 0) + (${#tail} > 0)))"
    [ "${n}" -le 7 ] || return 1
    for ((n = n + 1; n < 8; n++)); do fill+=':0'; done
    addr="${head}${head:+:}${fill}${tail:+:}${tail}"
  fi
  IFS=':' read -r -a groups <<<"${addr}"
  [ "${#groups[@]}" -eq 8 ] || return 1
  ip6=()
  for group in "${groups[@]}"; do
    case "${group}" in ?([0-9A-Fa-f])?([0-9A-Fa-f])?([0-9A-Fa-f])[0-9A-Fa-f]) ;; *) return 1 ;; esac
    ip6+=("$((16#${group}))")
  done
}

###
# Clear the host bits of the address in ip6.
# Globals:
#   ip6 - Modified.
# Arguments:
#   $1 - Prefix length.
ipv6_mask() {
  local i='' bits=''
  for i in 0 1 2 3 4 5 6 7; do
    bits="$((${1} - i * 16))" && bits="$((bits < 0 ? 0 : (bits > 16 ? 16 : bits)))"
    ip6[i]="$((ip6[i] & (0xFFFF << (16 - bits)) & 0xFFFF))"
  done
}

###
# Format the address in ip6 per RFC 5952: lower case, no leading zeros, the
# first longest run of two or more zero groups compressed to '::'.
# Globals:
#   ip6 - Read.
#   ret - Set to the text form.
# Arguments:
#   None
ipv6_format() {
  local i='' hex='' best='-1' best_len='1' run='0'
  for i in 0 1 2 3 4 5 6 7; do
    run="$(((run + 1) * (ip6[i] == 0)))"
    if [ "${run}" -gt "${best_len}" ]; then best="$((i - run + 1))" best_len="${run}"; fi
  done
  ret=''
  for i in 0 1 2 3 4 5 6 7; do
    if [ "${i}" -eq "${best}" ]; then
      ret+='::'
    elif [ "${i}" -lt "${best}" ] || [ "${i}" -ge "$((best + best_len))" ]; then
      case "${ret}" in '' | *:) ;; *) ret+=':' ;; esac
      printf -v hex '%x' "${ip6[i]}"
      ret+="${hex}"
    fi
  done
}

###
# Validate a network, clear its host bits and classify it.
# Globals:
#   ng4 - Read: the non-global IPv4 ranges as "integer length".
#   ng6 - Read: the non-global IPv6 ranges inside 2000::/3 as "first 48 bits
#         as integer, length".
#   net_key - Set to the sort key: family, address in hex, '/', length.
#   net_text, net_len - Set to the normalized network and its length.
#   net_cleared - Set to 1 if host bits were cleared.
#   net_nonglobal - Set to 1 if the network overlaps non-global space.
#   ret, ip6 - Modified.
# Arguments:
#   $1 - Family, 4 or 6.
#   $2 - Address.
#   $3 - Prefix length; empty for a single address.
# Returns:
#   0 if the address and the prefix length are valid, else 1.
net_parse() {
  local len="${3}" net='' range='' rnet='' m='' hex='' before=''
  net_nonglobal='0' net_cleared='0'
  if [ "${1}" = 4 ]; then
    : "${len:=32}"
    if ! is_decimal "${len}" 0 32 || ! ipv4_parse "${2}"; then return 1; fi
    net="$((ret & (0xFFFFFFFF << (32 - len)) & 0xFFFFFFFF))"
    if [ "${net}" -ne "${ret}" ]; then net_cleared='1'; fi
    # Aligned blocks overlap only if one contains the other.
    for range in "${ng4[@]}"; do
      rnet="${range% *}" m="${range#* }"
      if [ "${len}" -lt "${m}" ]; then m="${len}"; fi
      if [ "$((net >> (32 - m)))" -eq "$((rnet >> (32 - m)))" ]; then net_nonglobal='1'; fi
    done
    printf -v net_key '4%08x/%03d' "${net}" "${len}"
    net_text="$((net >> 24)).$((net >> 16 & 255)).$((net >> 8 & 255)).$((net & 255))/${len}"
  else
    : "${len:=128}"
    if ! is_decimal "${len}" 0 128 || ! ipv6_parse "${2}"; then return 1; fi
    before="${ip6[*]}"
    ipv6_mask "${len}"
    if [ "${before}" != "${ip6[*]}" ]; then net_cleared='1'; fi
    # Non-global: not inside 2000::/3, or overlapping a range of ng6
    if [ "${len}" -lt 3 ] || [ "$((ip6[0] & 0xE000))" -ne "$((0x2000))" ]; then net_nonglobal='1'; fi
    net="$(((ip6[0] << 32) | (ip6[1] << 16) | ip6[2]))"
    for range in "${ng6[@]}"; do
      rnet="${range% *}" m="${range#* }"
      if [ "${len}" -lt "${m}" ]; then m="${len}"; fi
      if [ "$((net >> (48 - m)))" -eq "$((rnet >> (48 - m)))" ]; then net_nonglobal='1'; fi
    done
    printf -v hex '%04x' "${ip6[@]}"
    printf -v net_key '6%s/%03d' "${hex}" "${len}"
    ipv6_format
    net_text="${ret}/${len}"
  fi
  net_len="${len}"
}

###
# Check whether a network covers another one of the same family completely.
# Arguments:
#   $1 - Sort key of the covering candidate.
#   $2 - Sort key of the other network.
# Returns:
#   0 if the candidate covers the other network, else 1.
net_covers() {
  local a="${1:1}" b="${2:1}" len='' n='' r=''
  len="$((10#${a#*/}))"
  [ "${len}" -le "$((10#${b#*/}))" ] || return 1
  n="$((len / 4))" r="$((len % 4))"
  [ "${a:0:n}" = "${b:0:n}" ] || return 1
  [ "${r}" -eq 0 ] || [ "$((16#${a:n:1} >> (4 - r)))" -eq "$((16#${b:n:1} >> (4 - r)))" ]
}

###
# Turn a sort key into the bit string of its network: the family digit, then
# the bits of the prefix. One network lies inside another exactly when its bit
# string starts with the other one's.
# Globals:
#   HEX_BITS - Read.
#   ret - Set to the bit string.
# Arguments:
#   $1 - Sort key, as net_parse sets it.
net_bits() {
  local hex="${1:1}" len='' bits='' i=''
  len="$((10#${hex#*/}))" hex="${hex%/*}"
  for ((i = 0; i * 4 < len; i++)); do bits+="${HEX_BITS[16#${hex:i:1}]}"; done
  ret="${1:0:1}${bits:0:len}"
}

###
# Turn the bit string of a network back into its sort key and its text.
# Globals:
#   net_key, net_text - Set.
#   ip6, ret - Modified.
# Arguments:
#   $1 - Bit string, as net_bits sets it.
net_from_bits() {
  local family="${1:0:1}" bits="${1:1}" len="$((${#1} - 1))" width='32' pad='' hex='' i='' n=''
  if [ "${family}" = 6 ]; then width='128'; fi
  printf -v pad '%*s' "$((width - len))" ''
  bits+="${pad// /0}"
  if [ "${family}" = 4 ]; then
    n="$((2#${bits}))"
    printf -v net_key '4%08x/%03d' "${n}" "${len}"
    net_text="$((n >> 24)).$((n >> 16 & 255)).$((n >> 8 & 255)).$((n & 255))/${len}"
    return 0
  fi
  ip6=()
  for ((i = 0; i < 128; i += 16)); do ip6+=("$((2#${bits:i:16}))"); done
  printf -v hex '%04x' "${ip6[@]}"
  printf -v net_key '6%s/%03d' "${hex}" "${len}"
  ipv6_format
  net_text="${ret}/${len}"
}

###
# Add networks to the index of the exclusions of the record being evaluated:
# their bit strings, and every shorter prefix of them.
# Globals:
#   ex_exact, ex_inner - Extended; spf_eval declares them for each record.
#   ret - Modified.
# Arguments:
#   $@ - Sort keys.
net_index() {
  local key='' i=''
  for key; do
    net_bits "${key}"
    ex_exact["${ret}"]='1'
    for ((i = 1; i < ${#ret}; i++)); do ex_inner["${ret:0:i}"]='1'; done
  done
}

###
# Take what the earlier exclusions of a record match out of the networks of a
# term: a network inside an exclusion is dropped, a network that holds one is
# split into the largest networks outside it.
# Globals:
#   ex_exact, ex_inner - Read: the index of the record's exclusions.
#   t_set - Read, then set to the remaining networks.
#   net_texts - Read and extended by the parts.
#   HARD_NETS - Read.
#   net_key, net_text, ip6, ret - Modified.
# Arguments:
#   $1 - Context for messages.
#   $2 - Term.
# Outputs:
#   Writes info lines to STDERR.
# Returns:
#   1 if more than HARD_NETS networks would remain.
net_subtract() {
  local key='' bits='' i='' n='' parts='' covered=''
  local -a queue=() out=()
  for key in "${t_set[@]}"; do
    net_bits "${key}"
    bits="${ret}" covered='0'
    for ((i = 1; i <= ${#bits}; i++)); do
      if [ -n "${ex_exact[${bits:0:i}]+set}" ]; then covered='1' && break; fi
    done
    if [ "${covered}" -eq 1 ]; then
      info "${1}: '${2}': ${net_texts[${key}]} lies inside an earlier exclusion"
      continue
    fi
    if [ -z "${ex_inner[${bits}]+set}" ]; then
      out+=("${key}")
      continue
    fi
    # Split each part that holds an exclusion into its two halves.
    queue=("${bits}") parts='' n='0'
    while [ "${n}" -lt "${#queue[@]}" ]; do
      bits="${queue[n]}" n="$((n + 1))"
      if [ -n "${ex_exact[${bits}]+set}" ]; then continue; fi
      if [ -n "${ex_inner[${bits}]+set}" ]; then
        queue+=("${bits}0" "${bits}1")
        continue
      fi
      net_from_bits "${bits}"
      net_texts["${net_key}"]="${net_text}"
      out+=("${net_key}")
      parts+=" ${net_text}"
      [ "${#out[@]}" -le "${HARD_NETS}" ] || return 1
    done
    info "${1}: '${2}': ${net_texts[${key}]} without the earlier exclusions is${parts}"
  done
  t_set=("${out[@]}")
}

###
# Add address families to a variable that holds a set of them.
# Arguments:
#   $1 - Name of the variable; its value is '', 4, 6 or 46.
#   $2 - Families to add.
fams_add() {
  local have="${!1}${2}" union=''
  case "${have}" in *4*) union+='4' ;; *) ;; esac
  case "${have}" in *6*) union+='6' ;; *) ;; esac
  printf -v "${1}" '%s' "${union}"
}

###
# Query DNS, once per name and type for the whole run.
# Globals:
#   dig_bin, opt_resolver, opt_timeout, opt_tries - Read.
#   dig_pid - Set to the running dig, so that a signal can stop it.
#   dns_cache, dns_void - Answers of this run, read and extended.
#   dns_rr - Set to the data of the answer records of the queried type.
#   dns_isvoid - Set to 1 for NXDOMAIN or no record of the type, else 0.
# Arguments:
#   $1 - Context for messages.
#   $2 - Name without trailing dot.
#   $3 - Record type.
# Outputs:
#   Writes info lines to STDERR. Exits with status 4 after an error on a
#   temporary failure.
dns_query() {
  local key="${3} ${2}" dig_fd='' rc='' line='' rtype='' rdata='' status='' flags=''
  local -a cmd=() lines=()
  dns_rr=()
  if [ -n "${dns_void[${key}]+set}" ]; then
    dns_isvoid="${dns_void[${key}]}"
    if [ "${dns_isvoid}" -eq 0 ]; then mapfile -t dns_rr <<<"${dns_cache[${key}]}"; fi
    info "${1}: ${2} ${3}: cached, ${#dns_rr[@]} record(s)"
    return 0
  fi
  cmd=("${dig_bin}" -r +noall +comments +answer "+time=${opt_timeout}" "+tries=${opt_tries}")
  if [ -n "${opt_resolver}" ]; then cmd+=("@${opt_resolver}"); fi
  # Unlike a command substitution, a process substitution lets a signal trap
  # run at once: mapfile and wait return when a trapped signal arrives.
  # shellcheck disable=SC2312 # wait collects dig's exit status below
  exec {dig_fd}< <(exec "${cmd[@]}" -t "${3}" -q "${2}." 2>/dev/null)
  dig_pid="$!"
  mapfile -t -u "${dig_fd}" lines
  exec {dig_fd}<&-
  # 2>/dev/null: no job report of Bash's own when dig dies of a signal
  wait "${dig_pid}" 2>/dev/null
  rc="$?"
  dig_pid=''
  # Comment lines carry the response code; the answer section can also hold
  # records of other types such as CNAME.
  for line in "${lines[@]}"; do
    case "${line}" in
      ';; ->>HEADER<<-'*) status="${line#*status: }" status="${status%%,*}" ;;
      ';; flags:'*) flags="${line#;; flags:}" flags=" ${flags%%;*} " ;;
      ';'* | '') ;;
      *)
        read -r _ _ _ rtype rdata <<<"${line}"
        if [ "${rtype}" = "${3}" ]; then dns_rr+=("${rdata}"); fi
        ;;
    esac
  done
  # dig exits with status 9 when no server replied. A server that does not
  # recurse answers with a referral, which is no statement about the name.
  if [ "${rc}" -ne 0 ]; then
    status="no reply, dig exit status ${rc}"
  elif [ -n "${status}" ] && [ "${flags}" = "${flags/ ra /}" ]; then
    status="${status} without recursion"
  fi
  case "${status}" in
    NOERROR) ;;
    NXDOMAIN) dns_rr=() ;;
    *) die 4 "${1}: DNS query for ${2} ${3} failed temporarily (${status:-no response code}); nothing written" ;;
  esac
  dns_isvoid="$((${#dns_rr[@]} == 0))"
  dns_void["${key}"]="${dns_isvoid}"
  printf -v rdata '%s\n' "${dns_rr[@]}"
  dns_cache["${key}"]="${rdata%$'\n'}"
  info "${1}: ${2} ${3}: ${status}, ${#dns_rr[@]} record(s)"
}

###
# Decode TXT presentation format and join the character-strings of a record
# without a separator (RFC 7208 section 3.3). Bytes outside printable ASCII
# stay as \DDD text, so they cannot form a valid term.
# Globals:
#   ret - Set to the joined record.
# Arguments:
#   $1 - Record data as printed by dig.
txt_join() {
  local rest="${1}" chunk='' code='' quoted='0' q='"' bs=$'\\'
  ret=''
  while [ -n "${rest}" ]; do
    # Inside quotes only '"' and '\' are special, outside also whitespace.
    if [ "${quoted}" -eq 1 ]; then chunk="${rest%%["${q}${bs}"]*}"; else chunk="${rest%%["${q}${bs}"[:space:]]*}"; fi
    ret+="${chunk}" rest="${rest:${#chunk}}"
    case "${rest}" in
      "${q}"*) quoted="$((1 - quoted))" rest="${rest:1}" ;;
      "${bs}"[0-9][0-9][0-9]*)
        code="$((10#${rest:1:3}))"
        if [ "${code}" -ge 32 ] && [ "${code}" -le 126 ]; then
          printf -v chunk '%03o' "${code}"
          printf -v chunk '%b' "\\0${chunk}"
        else
          chunk="${rest:0:4}"
        fi
        ret+="${chunk}" rest="${rest:4}"
        ;;
      "${bs}"?*) ret+="${rest:1:1}" rest="${rest:2}" ;;
      *) rest="${rest:1}" ;;
    esac
  done
}

# SPF evaluation. The functions that evaluate a policy return 1 on a permanent
# failure of the domain given by the user, after reporting it. A temporary DNS
# failure ends the run in dns_query.

###
# Apply the transformers and delimiters of a macro to its value (RFC 7208
# section 7.3): split the value at the delimiters, reverse the parts for 'r',
# keep the given number of right-hand parts and join them with dots. An
# upper-case macro letter also URL-escapes, which changes no character of a
# host name.
# Globals:
#   macro_out - Set to the expansion.
# Arguments:
#   $1 - Value, such as a domain.
#   $2 - Transformers and delimiters, for example '', '2', 'r' or '1r-'.
# Returns:
#   0 if expanded, 1 on a syntax error.
spf_macro_transform() {
  local spec="${2}" digits='' keep='' reverse='0' delims='.' i='' n=''
  local -a parts=() kept=()
  digits="${spec%%[!0-9]*}" spec="${spec:${#digits}}"
  case "${spec}" in [rR]*) reverse='1' spec="${spec:1}" ;; *) ;; esac
  if [ -n "${spec}" ]; then delims="${spec}"; fi
  IFS="${delims}" read -r -a parts <<<"${1}"
  n="${#parts[@]}" keep="${n}"
  if [ -n "${digits}" ]; then
    # Leading zeros do not count, zero is a syntax error, and more parts than
    # there are means all of them (RFC 7208 section 7.3).
    digits="${digits#"${digits%%[!0]*}"}"
    [ -n "${digits}" ] || return 1
    if [ "${#digits}" -le 3 ] && [ "$((10#${digits}))" -lt "${n}" ]; then keep="$((10#${digits}))"; fi
  fi
  for ((i = 0; i < n; i++)); do
    if [ "${reverse}" -eq 1 ]; then kept+=("${parts[n - 1 - i]}"); else kept+=("${parts[i]}"); fi
  done
  kept=("${kept[@]:n-keep}")
  printf -v macro_out '%s.' "${kept[@]}"
  macro_out="${macro_out%.}"
}

###
# Expand the macros of a domain-spec (RFC 7208 section 7): %{d}, %{o} and
# %{v} with their transformers, %%, %_, %-. The sender's domain, %{o}, is taken
# to be the domain given by the user. %{v} is in-addr for IPv4 senders and ip6
# for IPv6 senders; while u_fam holds both families, it expands to in-addr.
# Globals:
#   u_domain, u_fam - Read.
#   ret - Set to the expansion.
#   macro_v - Set to 1 if the domain-spec holds %{v}, else 0.
#   macro_out - Modified.
# Arguments:
#   $1 - Domain-spec.
#   $2 - Current domain.
# Returns:
#   0 if expanded, 1 if another macro needs a concrete sender, 2 on a syntax
#   error.
spf_expand() {
  local rest="${1}" pct='%' status='0' spec='' tail='' digits='' value=''
  ret='' macro_v='0'
  while :; do
    ret+="${rest%%"${pct}"*}"
    [ "${rest}" != "${rest#*"${pct}"}" ] || return "${status}"
    rest="${rest#*"${pct}"}"
    case "${rest}" in
      '{'*'}'*)
        # Checked with plain expansions: extended globs take quadratic time on
        # a long digit string.
        spec="${rest%%\}*}" rest="${rest#*\}}"
        spec="${spec:1}" tail="${spec:1}"
        digits="${tail%%[!0-9]*}" tail="${tail:${#digits}}"
        case "${tail}" in [rR]*) tail="${tail:1}" ;; *) ;; esac
        case "${tail}" in *[!-.+,/_=]*) return 2 ;; *) ;; esac
        case "${spec}" in
          [dDoOvV]*)
            case "${spec}" in
              [oO]*) value="${u_domain}" ;;
              [vV]*)
                macro_v='1' value='in-addr'
                if [ "${u_fam}" = 6 ]; then value='ip6'; fi
                ;;
              *) value="${2}" ;;
            esac
            spf_macro_transform "${value}" "${spec:1}" || return 2
            ret+="${macro_out}"
            ;;
          [slihpSLIHP]*) status='1' ;;
          *) return 2 ;;
        esac
        ;;
      '%'*) ret+='%' rest="${rest:1}" ;;
      '_'*) ret+=' ' rest="${rest:1}" ;;
      '-'*) ret+='%20' rest="${rest:1}" ;;
      *) return 2 ;;
    esac
  done
}

###
# Turn an expanded domain-spec into a query name: truncate it from the left to
# 253 characters (RFC 7208 section 7.3), remove one trailing dot, lower-case
# and check it.
# Globals:
#   ret - Set to the name.
# Arguments:
#   $1 - Expanded domain-spec.
spf_target_name() {
  local name="${1%.}"
  while [ "${#name}" -gt 253 ] && [ "${name}" != "${name#*.}" ]; do name="${name#*.}"; done
  ret="${name,,}"
  is_hostname "${ret}"
}

###
# Expand a domain-spec and turn it into a query name.
# Globals:
#   u_domain, u_fam - Read.
#   ret - Set to the name.
#   macro_v - Set to 1 if the domain-spec holds %{v}, else 0.
#   macro_out - Modified.
# Arguments:
#   $1 - Domain-spec.
#   $2 - Current domain.
# Returns:
#   0 with the name, 1 if a macro needs a concrete sender, 2 on a syntax error
#   or if the expansion is no valid host name.
spf_target() {
  spf_expand "${1}" "${2}"
  case "$?" in 0) ;; 1) return 1 ;; *) return 2 ;; esac
  spf_target_name "${ret}" || return 2
}

###
# Parse and check one term of an SPF record.
# Globals:
#   t_kind - Set to all, include, a, mx, ptr, ip4, ip6, exists, redirect or
#            modifier (exp and unknown modifiers, which are ignored).
#   t_pass - Set to 1 for the qualifier '+' or none, else 0.
#   t_name, t_addr - Set to the domain-spec and the address.
#   t_len4, t_len6 - Set to the prefix lengths; for ip6, t_len4 holds it.
#   u_domain, u_fam - Read by the checks.
#   ret, macro_out, macro_v, ip6, net_* - Modified by the checks.
# Arguments:
#   $1 - Term.
# Returns:
#   0 if the term is valid, 1 on a syntax error.
spf_parse_term() {
  local body="${1}" lower='' rest=''
  t_kind='' t_pass='1' t_name='' t_addr='' t_len4='' t_len6=''
  case "${body}" in
    [A-Za-z]*([A-Za-z0-9_.-])=*)
      lower="${body%%=*}" t_kind='modifier'
      if [ "${lower,,}" = 'redirect' ]; then t_kind='redirect' t_name="${body#*=}"; fi
      if [ "${t_kind}" = 'redirect' ] && [ -z "${t_name}" ]; then return 1; fi
      ;;
    *)
      case "${body}" in [-~?]*) t_pass='0' body="${body:1}" ;; +*) body="${body:1}" ;; *) ;; esac
      lower="${body,,}"
      case "${lower}" in
        all | ptr) t_kind="${lower}" ;;
        include:?* | exists:?* | ptr:?*) t_kind="${lower%%:*}" t_name="${body#*:}" ;;
        ip4:* | ip6:*)
          t_kind="${lower%%:*}" t_addr="${body#*:}"
          case "${t_addr}" in */) return 1 ;; */*) t_len4="${t_addr##*/}" t_addr="${t_addr%/*}" ;; *) ;; esac
          net_parse "${t_kind#ip}" "${t_addr}" "${t_len4}" || return 1
          ;;
        a | a[:/]* | mx | mx[:/]*)
          t_kind="${lower%%[:/]*}"
          rest="${body:${#t_kind}}"
          case "${rest}" in *//+([0-9])) t_len6="${rest##*//}" rest="${rest%//*}" ;; *) ;; esac
          case "${rest}" in */+([0-9])) t_len4="${rest##*/}" rest="${rest%/*}" ;; *) ;; esac
          if [ -n "${t_len4}" ] && ! is_decimal "${t_len4}" 0 32; then return 1; fi
          if [ -n "${t_len6}" ] && ! is_decimal "${t_len6}" 0 128; then return 1; fi
          case "${rest}" in '') ;; :?*) t_name="${rest:1}" ;; *) return 1 ;; esac
          ;;
        *) return 1 ;;
      esac
      ;;
  esac
  [ -n "${t_name}" ] || return 0
  # A placeholder domain checks the macro syntax and the expanded name.
  spf_expand "${t_name}" 'example.com'
  case "$?" in 0) spf_target_name "${ret}" ;; 1) return 0 ;; *) return 1 ;; esac
}

###
# Count DNS lookups and void lookups of the domain given by the user, for each
# address family that u_fam holds, as an SPF check for a sender of that family
# would count them, and the lookups of both families together for the hard
# cap. Then check the limits of RFC 7208 section 4.6.4, which warn or with
# --strict fail, and the hard cap, which always fails.
# Globals:
#   u_lookups, u_lookups4, u_lookups6, u_void4, u_void6, u_warn_* - Modified.
#   u_fam, HARD_LOOKUPS, RFC_LOOKUPS, RFC_VOIDS - Read.
# Arguments:
#   $1 - Context for messages.
#   $2 - Additional DNS lookups for IPv4 senders.
#   $3 - Additional DNS lookups for IPv6 senders.
#   $4 - Additional void lookups for IPv4 senders.
#   $5 - Additional void lookups for IPv6 senders.
# Outputs:
#   Writes a warning or an error to STDERR when a limit is exceeded; the
#   warning names the address family when only one exceeds the limit.
# Returns:
#   1 on a permanent failure.
spf_count() {
  local over='' n4='0' n6='0'
  case "${u_fam}" in *4*) n4="${2}" u_lookups4="$((u_lookups4 + ${2}))" u_void4="$((u_void4 + ${4}))" ;; *) ;; esac
  case "${u_fam}" in *6*) n6="${3}" u_lookups6="$((u_lookups6 + ${3}))" u_void6="$((u_void6 + ${5}))" ;; *) ;; esac
  # A term evaluated for both families at once is one lookup of the run.
  u_lookups="$((u_lookups + (n4 > n6 ? n4 : n6)))"
  [ "${u_lookups}" -le "${HARD_LOOKUPS}" ] || fail "${1}: more than ${HARD_LOOKUPS} DNS lookups" || return
  if [ "${u_lookups4}" -gt "${RFC_LOOKUPS}" ] && [ "${u_warn_lookups4}" -eq 0 ]; then u_warn_lookups4='1' over+='4'; fi
  if [ "${u_lookups6}" -gt "${RFC_LOOKUPS}" ] && [ "${u_warn_lookups6}" -eq 0 ]; then u_warn_lookups6='1' over+='6'; fi
  spf_exceeded "${1}" "more than ${RFC_LOOKUPS} DNS lookups" "${over}" || return 1
  over=''
  if [ "${u_void4}" -gt "${RFC_VOIDS}" ] && [ "${u_warn_void4}" -eq 0 ]; then u_warn_void4='1' over+='4'; fi
  if [ "${u_void6}" -gt "${RFC_VOIDS}" ] && [ "${u_warn_void6}" -eq 0 ]; then u_warn_void6='1' over+='6'; fi
  spf_exceeded "${1}" "more than ${RFC_VOIDS} void lookups" "${over}"
}

###
# Report a limit that the senders of some address families exceed, naming the
# family when it is only one.
# Globals:
#   opt_strict - Read by spf_limit.
# Arguments:
#   $1 - Context for messages.
#   $2 - Violation.
#   $3 - Families that exceed the limit now: '', 4, 6 or 46.
# Outputs:
#   Writes the warning or the error to STDERR.
# Returns:
#   1 with --strict.
spf_exceeded() {
  case "${3}" in
    '') ;;
    4 | 6) spf_limit "${1}" "${2} for IPv${3} senders" ;;
    *) spf_limit "${1}" "${2}" ;;
  esac
}

###
# Report a processing-limit violation as a warning, or with --strict as a
# permanent failure.
# Globals:
#   opt_strict - Read.
# Arguments:
#   $1 - Context for messages.
#   $2 - Violation.
# Outputs:
#   Writes the warning or the error to STDERR.
# Returns:
#   1 with --strict.
spf_limit() {
  if [ "${opt_strict}" -eq 0 ]; then
    warn "${1}: ${2} (RFC 7208 section 4.6.4); SPF checkers may answer permerror"
    return 0
  fi
  fail "${1}: ${2} (RFC 7208 section 4.6.4), a permanent failure with --strict"
}

###
# Report a term that passes but whose senders cannot be listed, because they
# depend on a particular connection: a warning, or with --strict a permanent
# failure.
# Globals:
#   opt_strict - Read.
# Arguments:
#   $1 - Context for messages.
#   $2 - Term.
#   $3 - Reason.
# Outputs:
#   Writes the warning or the error to STDERR.
# Returns:
#   1 with --strict.
spf_unlisted() {
  if [ "${opt_strict}" -eq 0 ]; then
    warn "${1}: '${2}' ${3}, it adds nothing to the list"
    return 0
  fi
  fail "${1}: '${2}' ${3}, a permanent failure with --strict"
}

###
# Find the effect of earlier exclusions that are not exact on a term that
# passes. One that may exclude too little, because its senders cannot be
# listed, makes the list broader than the policy; one that may exclude too
# much makes the list lack senders. Each warns once per domain given by the
# user, unless the record is read as the target of an include that does not
# pass, whose outer record reports it instead.
# Globals:
#   u_neg - Read.
#   u_warn_broader, u_warn_lack - Set once warned.
#   excl_extra, excl_missing - Set to the families of the term for which its
#                              networks may hold too much or too little.
# Arguments:
#   $1 - Context for messages.
#   $2 - Families that the term applies to.
#   $3 - Term.
#   $4 - Last earlier exclusion that may exclude too little for IPv4 senders,
#        or empty.
#   $5 - The same for IPv6 senders.
#   $6 - Last earlier exclusion that may exclude too much for IPv4 senders, or
#        empty.
#   $7 - The same for IPv6 senders.
# Outputs:
#   Writes the warnings to STDERR.
spf_excl_effect() {
  local prev=''
  excl_extra='' excl_missing=''
  case "${2}" in *4*) if [ -n "${4}" ]; then excl_extra+='4' prev="${4}"; fi ;; *) ;; esac
  case "${2}" in *6*) if [ -n "${5}" ]; then excl_extra+='6' prev="${prev:-${5}}"; fi ;; *) ;; esac
  if [ -n "${prev}" ] && [ "${u_neg}" -eq 0 ] && [ "${u_warn_broader}" -eq 0 ]; then
    u_warn_broader='1'
    warn "${1}: '${prev}' precedes '${3}': the list may be broader than the policy," \
      'because the senders of that exclusion cannot be listed'
  fi
  prev=''
  case "${2}" in *4*) if [ -n "${6}" ]; then excl_missing+='4' prev="${6}"; fi ;; *) ;; esac
  case "${2}" in *6*) if [ -n "${7}" ]; then excl_missing+='6' prev="${prev:-${7}}"; fi ;; *) ;; esac
  if [ -n "${prev}" ] && [ "${u_neg}" -eq 0 ] && [ "${u_warn_lack}" -eq 0 ]; then
    u_warn_lack='1'
    warn "${1}: '${prev}' precedes '${3}': the list may lack senders that the policy" \
      'authorizes, because that exclusion may take out more than the policy does'
  fi
}

###
# Add a network to the networks that the current term matches. A network of a
# term that passes must pass the prefix length guard and the non-global filter;
# a network of an exclusion is taken as it is, also when the record is read as
# the target of an include that does not pass.
# Globals:
#   t_set, net_texts - Extended.
#   u_neg, opt_min4, opt_min6, opt_non_global - Read.
#   net_* - Set by net_parse.
# Arguments:
#   $1 - Context for messages.
#   $2 - Origin for messages.
#   $3 - Family, 4 or 6.
#   $4 - Address.
#   $5 - Prefix length, may be empty.
#   $6 - 1 if the term passes, else 0.
# Outputs:
#   Writes an error, a warning or info lines to STDERR.
# Returns:
#   1 on a permanent failure.
spf_add() {
  local min="${opt_min4}"
  net_parse "${3}" "${4}" "${5}" || fail "${1}: ${2}: invalid address '${4}' in the DNS answer" || return
  if [ "${6}" -eq 0 ] || [ "${u_neg}" -eq 1 ]; then
    if [ "${6}" -eq 0 ]; then info "${1}: ${2}: ${net_text}, excluded from the later terms"; else info "${1}: ${2}: ${net_text}"; fi
    t_set+=("${net_key}") net_texts["${net_key}"]="${net_text}"
    return 0
  fi
  if [ "${3}" = 6 ]; then min="${opt_min6}"; fi
  [ "${net_len}" -ge "${min}" ] || fail "${1}: ${2}: ${net_text} is shorter than the minimum /${min}" || return
  if [ "${net_cleared}" -eq 1 ]; then info "${1}: ${2}: host bits cleared, ${4}/${5} is ${net_text}"; fi
  if [ "${net_nonglobal}" -eq 1 ] && [ "${opt_non_global}" -eq 0 ]; then
    warn "${1}: ${2}: dropped ${net_text}, it is not global unicast"
    return 0
  fi
  info "${1}: ${2}: ${net_text}"
  t_set+=("${net_key}") net_texts["${net_key}"]="${net_text}"
}

###
# Evaluate an a or mx mechanism from the t_* globals.
# Globals:
#   t_kind, t_len4, t_len6, u_fam, RFC_MX_NAMES, HARD_MX_NAMES - Read.
#   u_mx_names - Modified.
#   t_set, net_texts - Extended through spf_add.
#   dns_rr, dns_isvoid, ret - Modified by the helpers it calls.
# Arguments:
#   $1 - Context for messages.
#   $2 - Name to look up, expanded.
#   $3 - Term.
#   $4 - 1 if the term passes, else 0.
# Outputs:
#   Writes errors, warnings and info lines to STDERR.
# Returns:
#   1 on a permanent failure.
spf_mech_addr() {
  local kind="${t_kind}" len4="${t_len4:-32}" len6="${t_len6:-128}" name="${2}"
  local host='' rr='' family='' type='' len='' what=''
  local -a hosts=() answers=() void=()
  hosts=("${name}")
  if [ "${kind}" = 'mx' ]; then
    dns_query "${1}" "${name}" 'MX'
    answers=("${dns_rr[@]}") hosts=()
    if [ "${dns_isvoid}" -eq 1 ]; then spf_count "${1}" 0 0 1 1 || return 1; fi
    for rr in "${answers[@]}"; do
      host="${rr#* }" host="${host%.}"
      # An empty exchange is a null MX (RFC 7505) and yields nothing.
      if [ -z "${host}" ]; then continue; fi
      if is_hostname "${host}"; then hosts+=("${host,,}"); else warn "${1}: '${3}': skipped exchange '${rr}'"; fi
    done
    if [ "${#hosts[@]}" -gt "${RFC_MX_NAMES}" ]; then
      what=''
      if [ "${#u_fam}" -eq 1 ]; then what=" for IPv${u_fam} senders"; fi
      spf_limit "${1}" "'${3}' has more than ${RFC_MX_NAMES} MX names${what}" || return 1
    fi
    # Each MX name costs a query per address family, so their total is capped.
    u_mx_names="$((u_mx_names + ${#hosts[@]}))"
    [ "${u_mx_names}" -le "${HARD_MX_NAMES}" ] || fail "${1}: more than ${HARD_MX_NAMES} MX names" || return
  fi
  for host in "${hosts[@]}"; do
    void=([4]='0' [6]='0')
    for family in 4 6; do
      case "${u_fam}" in *"${family}"*) ;; *) continue ;; esac
      type='A' len="${len4}"
      if [ "${family}" = 6 ]; then type='AAAA' len="${len6}"; fi
      dns_query "${1}" "${host}" "${type}"
      void[family]="${dns_isvoid}" answers=("${dns_rr[@]}")
      for rr in "${answers[@]}"; do
        spf_add "${1}" "${3} (${host} ${type})" "${family}" "${rr}" "${len}" "${4}" || return 1
      done
    done
    # An SPF check queries one family, so each family counts on its own.
    if [ "${kind}" = 'a' ]; then spf_count "${1}" 0 0 "${void[4]}" "${void[6]}" || return 1; fi
  done
}

###
# Evaluate an exists mechanism whose name needs no concrete sender (RFC 7208
# section 5.7): the name has an A record for every sender or for none; it is
# an A record also for IPv6 senders.
# In the target of an include that does not pass, a matching exists that passes
# yields every address of the families of u_fam.
# Globals:
#   u_fam, u_neg, ALL4, ALL6 - Read.
#   t_end - Set to 1 if the mechanism matches, which ends the record for the
#           families of u_fam.
#   t_set - Extended by every address when the record is read that way.
#   net_texts - Extended.
#   dns_rr, dns_isvoid - Modified by dns_query.
#   u_lookups*, u_void*, u_warn_* - Modified by spf_count.
# Arguments:
#   $1 - Context for messages.
#   $2 - Name to look up, expanded.
#   $3 - Term.
#   $4 - 1 if the mechanism passes, else 0.
# Outputs:
#   Writes an error or info lines to STDERR.
# Returns:
#   1 on a permanent failure.
spf_mech_exists() {
  local family=''
  t_end='0'
  if [ "${#u_fam}" -eq 1 ]; then family="IPv${u_fam} "; fi
  dns_query "${1}" "${2}" 'A'
  if [ "${dns_isvoid}" -eq 1 ]; then
    info "${1}: '${3}' matches no ${family}sender"
    spf_count "${1}" 0 0 1 1
    return
  fi
  t_end='1'
  if [ "${4}" -eq 1 ] && [ "${u_neg}" -eq 1 ]; then
    info "${1}: '${3}' matches every ${family}sender"
    spf_all
    return 0
  fi
  [ "${4}" -eq 0 ] || fail "${1}: '${3}' authorizes every ${family}address, which cannot be a list" || return
  info "${1}: '${3}' matches every ${family}sender and ends the record for them"
}

###
# Add every address of the families of u_fam to the networks of the term.
# Globals:
#   u_fam, ALL4, ALL6 - Read.
#   t_set, net_texts - Extended.
spf_all() {
  case "${u_fam}" in *4*) t_set+=("${ALL4}") net_texts["${ALL4}"]='0.0.0.0/0' ;; *) ;; esac
  case "${u_fam}" in *6*) t_set+=("${ALL6}") net_texts["${ALL6}"]='::/0' ;; *) ;; esac
}

###
# Evaluate the policy of an include or redirect target for the families of
# u_fam. The target of an include that does not pass is read with u_neg set.
# Globals:
#   u_stack, u_done, u_done_set - Read and modified.
#   u_fam, u_neg - Read; restored after the evaluation of the target.
#   u_domain, u_lookups4, u_lookups6, u_void4, u_void6, MAX_DEPTH - Read.
#   t_set - Set to the networks for which the target passes.
#   t_missing, t_extra - Set to the families for which these networks may lack
#                        senders or hold too much.
#   ret - Modified by the helpers it calls.
# Arguments:
#   $1 - Recursion depth of the current domain.
#   $2 - Chain that led to the current domain.
#   $3 - 'include' or 'redirect'.
#   $4 - Target domain, expanded.
#   $5 - 1 if the term passes, else 0.
# Outputs:
#   Writes errors, warnings and info lines to STDERR.
# Returns:
#   1 on a permanent failure.
spf_descend() {
  local sep=':' target="${4}" chain='' fam="${u_fam}" neg="${u_neg}" done_fam='' l4='' l6='' v4='' v6=''
  local missing='' extra='' key='' cache=''
  local -a keys=()
  if [ "${3}" = 'redirect' ]; then sep='='; fi
  chain="${2} > ${3}${sep}${target}"
  [ -z "${u_stack[${target}]+set}" ] \
    || fail "${u_domain}${chain}: loop, ${target} is already being evaluated" || return
  [ "${1}" -lt "${MAX_DEPTH}" ] || fail "${u_domain}${chain}: recursion deeper than ${MAX_DEPTH} levels" || return
  if [ "${5}" -eq 0 ]; then u_neg='1'; fi
  # Read that way, a target has other networks, so it is cached apart.
  cache="${u_neg}${target}"
  if [ -n "${u_done[${cache}]+set}" ]; then read -r done_fam l4 l6 v4 v6 missing extra <<<"${u_done[${cache}]}"; fi
  if [ -n "${done_fam}" ] && [ -z "${fam//["${done_fam}"]/}" ]; then
    # Evaluated once for these families, counted again, as an SPF check would
    # query it again.
    u_neg="${neg}"
    lookups_text "${l4}" "${l6}"
    info "${u_domain}${chain}: evaluated before, its ${ret} count again"
    read -r -a keys <<<"${u_done_set[${cache}]}"
    t_set=() t_missing="${missing//[!"${fam}"]/}" t_extra="${extra//[!"${fam}"]/}"
    for key in "${keys[@]}"; do
      case "${fam}" in *"${key:0:1}"*) t_set+=("${key}") ;; *) ;; esac
    done
    spf_count "${u_domain}${chain}" "${l4}" "${l6}" "${v4}" "${v6}"
    return
  fi
  l4="${u_lookups4}" l6="${u_lookups6}" v4="${u_void4}" v6="${u_void6}"
  u_stack["${target}"]='1'
  spf_eval "${target}" "$((${1} + 1))" "${chain}" || return 1
  unset "u_stack[${target}]"
  u_fam="${fam}" u_neg="${neg}" t_set=("${eval_set[@]}") t_missing="${eval_missing}" t_extra="${eval_extra}"
  # '-' stands for no family, so that read keeps the fields apart.
  u_done["${cache}"]="${fam} $((u_lookups4 - l4)) $((u_lookups6 - l6)) $((u_void4 - v4)) $((u_void6 - v6)) ${t_missing:--} ${t_extra:--}"
  u_done_set["${cache}"]="${t_set[*]}"
}

###
# Describe a number of DNS lookups for the families of u_fam.
# Globals:
#   u_fam - Read.
#   ret - Set to the description.
# Arguments:
#   $1 - DNS lookups for IPv4 senders.
#   $2 - DNS lookups for IPv6 senders.
lookups_text() {
  case "${u_fam}" in
    4) ret="${1} DNS lookup(s)" ;;
    6) ret="${2} DNS lookup(s)" ;;
    *)
      ret="${1} DNS lookup(s)"
      if [ "${1}" -ne "${2}" ]; then ret+=" for IPv4 senders, ${2} for IPv6 senders"; fi
      ;;
  esac
}

###
# Evaluate the SPF policy of a domain: select its SPF record, check the syntax
# of every term, then evaluate the mechanisms in order and the redirect, for
# the address families of u_fam. The first mechanism that matches decides
# (RFC 7208 section 4.6.2), so a mechanism that passes adds only what no
# earlier mechanism that does not pass matches. A term whose name holds %{v} is
# evaluated once per family. A mechanism that matches every sender of a family
# without passing ends the record for that family.
# Globals:
#   u_domain, u_neg - Read.
#   u_fam - Read; changed during the evaluation, restored by the caller.
#   eval_set - Set to the networks for which the record passes.
#   eval_missing, eval_extra - Set to the families for which these networks may
#                              lack senders or hold too much.
#   ex_exact, ex_inner - Declared for the record; its exclusions.
#   dns_rr, dns_isvoid, ret, macro_v, t_*, excl_*, net_*, u_* - Modified by the
#     helpers it calls.
# Arguments:
#   $1 - Domain whose record is evaluated (the current domain).
#   $2 - Recursion depth.
#   $3 - Chain of include and redirect steps that led here.
# Outputs:
#   Writes errors, warnings and info lines to STDERR.
# Returns:
#   1 on a permanent failure.
spf_eval() {
  local ctx="${u_domain}${3}" record='' count='0' rr='' term='' redirect='' kind='' pass='' family=''
  local fam="${u_fam}" ended='' what='' match='' key='' stop='0' missing='' extra=''
  # The last exclusion so far that may exclude too little (few) or too much
  # (many), per family
  local few4='' few6='' many4='' many6=''
  local -a terms=() fams=()
  local -A pset=() ex_exact=() ex_inner=()
  dns_query "${ctx}" "${1}" 'TXT'
  if [ "${dns_isvoid}" -eq 1 ] && [ "${2}" -gt 0 ]; then spf_count "${ctx}" 0 0 1 1 || return 1; fi
  for rr in "${dns_rr[@]}"; do
    txt_join "${rr}"
    case "${ret,,}" in 'v=spf1' | 'v=spf1 '*) record="${ret}" count="$((count + 1))" ;; *) ;; esac
  done
  [ "${count}" -gt 0 ] || fail "${ctx}: no SPF record found" || return
  [ "${count}" -eq 1 ] || fail "${ctx}: ${count} SPF records found, only one is allowed" || return
  info "${ctx}: SPF record: ${record}"
  IFS=' ' read -r -a terms <<<"${record}"
  for term in "${terms[@]:1}"; do
    spf_parse_term "${term}" || fail "${ctx}: syntax error in term '${term}'" || return
    if [ "${t_kind}" = 'redirect' ]; then
      [ -z "${redirect}" ] || fail "${ctx}: more than one redirect modifier" || return
      redirect="${t_name}"
    fi
  done
  for term in "${terms[@]:1}"; do
    spf_parse_term "${term}"
    kind="${t_kind}" pass="${t_pass}"
    case "${kind}" in
      redirect | modifier) continue ;;
      all)
        # Ends the evaluation of this record; a redirect is ignored. Read as
        # the target of an include that does not pass, +all yields everything.
        stop='1'
        if [ "${pass}" -eq 1 ] && [ "${u_neg}" -eq 1 ]; then
          t_set=()
          spf_all
          spf_take "${ctx}" "${term}" || return 1
        elif [ "${pass}" -eq 1 ]; then
          what='every address'
          if [ "${#fam}" -eq 1 ]; then what="every IPv${fam} address"; fi
          fail "${ctx}: '${term}' authorizes ${what}, which cannot be a list"
          return
        fi
        break
        ;;
      include | a | mx | ptr | exists) spf_count "${ctx}" 1 1 0 0 || return 1 ;;
      *) ;;
    esac
    # The families whose senders the term can match: ip4 and ip6 match one.
    match="${fam}"
    case "${kind}" in ip4 | ip6) match="${fam//[!"${kind#ip}"]/}" ;; *) ;; esac
    if [ -z "${match}" ]; then
      info "${ctx}: '${term}' skipped, only IPv${fam} senders reach it"
      continue
    fi
    fams=("${fam}")
    case "${kind}" in
      a | mx | include | exists)
        spf_target "${t_name:-${1}}" "${1}"
        case "$?" in
          0) if [ "${macro_v}" -eq 1 ] && [ "${#fam}" -eq 2 ]; then fams=(4 6); fi ;;
          1) kind='unlisted' ;;
          *) fail "${ctx}: '${term}' names an invalid domain" || return ;;
        esac
        ;;
      *) ;;
    esac
    # Terms whose senders cannot be listed: a passing one leaves senders out,
    # one that does not pass is an exclusion that may take out too little.
    case "${kind}" in
      ptr | unlisted)
        if [ "${pass}" -eq 0 ]; then
          case "${fam}" in *4*) few4="${term}" ;; *) ;; esac
          case "${fam}" in *6*) few6="${term}" ;; *) ;; esac
        else
          what='needs a concrete sender for its macro'
          if [ "${kind}" = 'ptr' ]; then what='cannot be enumerated'; fi
          # Read for an outer exclusion, the outer record reports it.
          if [ "${u_neg}" -eq 0 ]; then spf_unlisted "${ctx}" "${term}" "${what}" || return 1; fi
          fams_add missing "${fam}"
        fi
        continue
        ;;
      exists) ;;
      *)
        if [ "${pass}" -eq 1 ]; then
          spf_excl_effect "${ctx}" "${match}" "${term}" "${few4}" "${few6}" "${many4}" "${many6}"
          fams_add extra "${excl_extra}"
          fams_add missing "${excl_missing}"
        fi
        ;;
    esac
    ended=''
    for family in "${fams[@]}"; do
      if [ "${#fams[@]}" -gt 1 ]; then
        # Expanded for this family; evaluating the other one changed t_* and ret.
        u_fam="${family}"
        spf_parse_term "${term}"
        spf_target "${t_name}" "${1}" || fail "${ctx}: '${term}' names an invalid domain" || return
      fi
      t_set=() t_missing='' t_extra=''
      case "${kind}" in
        ip4 | ip6) spf_add "${ctx}" "${term}" "${kind#ip}" "${t_addr}" "${t_len4}" "${pass}" || return 1 ;;
        a | mx) spf_mech_addr "${ctx}" "${ret}" "${term}" "${pass}" || return 1 ;;
        include) spf_descend "${2}" "${3}" 'include' "${ret}" "${pass}" || return 1 ;;
        *)
          spf_mech_exists "${ctx}" "${ret}" "${term}" "${pass}" || return 1
          if [ "${t_end}" -eq 1 ]; then ended+="${family}"; fi
          ;;
      esac
      if [ "${pass}" -eq 1 ]; then
        fams_add missing "${t_missing}"
        fams_add extra "${t_extra}"
        spf_take "${ctx}" "${term}" || return 1
      else
        # An include target that lacks senders excludes too little, one that
        # holds too much excludes too much.
        case "${t_missing}" in *4*) few4="${term}" ;; *) ;; esac
        case "${t_missing}" in *6*) few6="${term}" ;; *) ;; esac
        case "${t_extra}" in *4*) many4="${term}" ;; *) ;; esac
        case "${t_extra}" in *6*) many6="${term}" ;; *) ;; esac
        net_index "${t_set[@]}"
      fi
    done
    u_fam="${fam}"
    if [ -n "${ended}" ]; then
      fam="${fam//["${ended}"]/}"
      if [ -z "${fam}" ]; then
        stop='1'
        break
      fi
      u_fam="${fam}"
    fi
  done
  if [ "${stop}" -eq 0 ] && [ -n "${redirect}" ]; then
    spf_count "${ctx}" 1 1 0 0 || return 1
    spf_excl_effect "${ctx}" "${fam}" "redirect=${redirect}" "${few4}" "${few6}" "${many4}" "${many6}"
    fams_add extra "${excl_extra}"
    fams_add missing "${excl_missing}"
    spf_target "${redirect}" "${1}"
    case "$?" in
      0)
        fams=("${fam}")
        if [ "${macro_v}" -eq 1 ] && [ "${#fam}" -eq 2 ]; then fams=(4 6); fi
        for family in "${fams[@]}"; do
          if [ "${#fams[@]}" -gt 1 ]; then
            u_fam="${family}"
            spf_target "${redirect}" "${1}" || fail "${ctx}: 'redirect=${redirect}' names an invalid domain" || return
          fi
          t_set=() t_missing='' t_extra=''
          spf_descend "${2}" "${3}" 'redirect' "${ret}" 1 || return 1
          fams_add missing "${t_missing}"
          fams_add extra "${t_extra}"
          spf_take "${ctx}" "redirect=${redirect}" || return 1
        done
        ;;
      1)
        if [ "${u_neg}" -eq 0 ]; then
          spf_unlisted "${ctx}" "redirect=${redirect}" 'needs a concrete sender for its macro' || return 1
        fi
        fams_add missing "${fam}"
        ;;
      *) fail "${ctx}: 'redirect=${redirect}' names an invalid domain" || return ;;
    esac
  fi
  eval_set=("${!pset[@]}") eval_missing="${missing}" eval_extra="${extra}"
}

###
# Add the networks of a passing term to the record's networks, without what
# the record's earlier exclusions match.
# Globals:
#   t_set - Read; changed by net_subtract.
#   pset, ex_exact - Read and extended: the locals of the calling spf_eval.
#   HARD_NETS - Read.
# Arguments:
#   $1 - Context for messages.
#   $2 - Term.
# Outputs:
#   Writes an error or info lines to STDERR.
# Returns:
#   1 if the record holds more than HARD_NETS networks.
spf_take() {
  local key=''
  if [ "${#ex_exact[@]}" -gt 0 ] && [ "${#t_set[@]}" -gt 0 ]; then
    net_subtract "${1}" "${2}" \
      || fail "${1}: '${2}': split around the earlier exclusions, it gives more than ${HARD_NETS}" \
        "networks, the limit for one domain" || return
  fi
  for key in "${t_set[@]}"; do pset["${key}"]='1'; done
  [ "${#pset[@]}" -le "${HARD_NETS}" ] || fail "${1}: more than ${HARD_NETS} networks, the limit for one domain" || return
}

###
# Evaluate one domain given by the user, for the address family of -4 or -6 or
# for both, and merge its networks into the list.
# Globals:
#   u_*, eval_set - Reset and used.
#   opt_family, net_texts - Read.
#   all_nets - Extended.
# Arguments:
#   $1 - Domain.
# Outputs:
#   Writes errors, warnings and info lines to STDERR.
# Returns:
#   1 on a permanent failure of the policy.
eval_user_domain() {
  local key=''
  u_domain="${1}" u_fam="${opt_family:-46}" u_neg='0' u_lookups='0' u_lookups4='0' u_lookups6='0' u_void4='0' u_void6='0' u_mx_names='0'
  u_warn_lookups4='0' u_warn_lookups6='0' u_warn_void4='0' u_warn_void6='0' u_warn_broader='0' u_warn_lack='0'
  u_stack=() u_done=() u_done_set=()
  u_stack["${1}"]='1'
  spf_eval "${1}" 0 '' || return 1
  for key in "${eval_set[@]}"; do all_nets["${key}"]="${net_texts[${key}]}"; done
  u_fam="${opt_family:-46}"
  lookups_text "${u_lookups4}" "${u_lookups6}"
  info "${1}: ${#eval_set[@]} network(s), ${ret}"
}

###
# Sort the collected networks, drop covered ones with --collapse, filter them
# by family and format them. The networks of each family together must not
# cover more addresses than one network of --max-total4 or --max-total6 bits.
# The sum is kept in units of 2^-32 of that network, so it cannot overflow;
# a network smaller than one unit counts as one.
# Globals:
#   all_nets, opt_collapse, opt_family, opt_cidr, opt_total4, opt_total6 - Read.
#   result - Set to the output lines.
# Arguments:
#   None
# Outputs:
#   Writes an error or info lines to STDERR.
# Returns:
#   1 if sort fails or the networks cover too many addresses.
build_list() {
  local sorted='' key='' text='' last='' outer='' total='0' bits='' len='' size='' limit="$((1 << 32))"
  result=()
  [ "${#all_nets[@]}" -gt 0 ] || return 0
  sorted="$(printf '%s\n' "${!all_nets[@]}" | sort)" || fail 'sort failed' || return
  while IFS= read -r key; do
    text="${all_nets[${key}]}"
    if [ -n "${opt_family}" ] && [ "${key:0:1}" != "${opt_family}" ]; then continue; fi
    if [ "${outer:0:1}" != "${key:0:1}" ]; then outer='' total='0'; fi
    # A network inside the last counted one adds no addresses.
    if [ -z "${outer}" ] || ! net_covers "${outer}" "${key}"; then
      outer="${key}" len="$((10#${key#*/}))" bits="${opt_total6}"
      if [ "${key:0:1}" = 4 ]; then bits="${opt_total4}"; fi
      size="$((len < bits ? 0 : (len - bits > 32 ? 1 : 1 << (32 - (len - bits)))))"
      if [ "${len}" -lt "${bits}" ] || [ "${size}" -gt "$((limit - total))" ]; then
        fail "the IPv${key:0:1} networks of the list cover more addresses than a /${bits}" \
          "(--max-total${key:0:1}), reached at ${text}"
        return
      fi
      total="$((total + size))"
    fi
    if [ "${opt_collapse}" -eq 1 ] && [ "${last:0:1}" = "${key:0:1}" ] && net_covers "${last}" "${key}"; then
      info "collapse: ${text} is covered by ${all_nets[${last}]}"
      continue
    fi
    last="${key}"
    if [ "${opt_cidr}" -eq 0 ]; then
      case "${key}" in 4*/032 | 6*/128) text="${text%/*}" ;; *) ;; esac
    fi
    result+=("${text}")
  done <<<"${sorted}"
}

###
# Print the list, or write it to the output file atomically: a temporary file
# in the same directory gets the content and the mode and is renamed over the
# file. An unchanged list leaves the file untouched.
# Globals:
#   result, opt_output, opt_mode, out_dir, out_base - Read.
#   tmp_file - Set to the temporary file while the list is written; emptied
#     once it is renamed.
# Arguments:
#   None
# Outputs:
#   Writes the list to STDOUT without --output; an error or info lines to
#   STDERR.
# Returns:
#   1 if the list cannot be written.
write_list() {
  local content='' existing='' restore=''
  if [ "${#result[@]}" -gt 0 ]; then printf -v content '%s\n' "${result[@]}"; fi
  if [ -z "${opt_output}" ]; then
    # Bash's own write error would come first, outside the message format
    printf '%s' "${content}" 2>/dev/null || fail 'cannot write to standard output' || return
    return 0
  fi
  # read returns 1 at the end of the file and 0 at a NUL byte.
  if [ -f "${opt_output}" ] && [ -r "${opt_output}" ] \
    && ! IFS= read -r -d '' existing <"${opt_output}" && [ "${existing}" = "${content}" ]; then
    [ -z "${opt_mode}" ] || chmod -- "${opt_mode}" "${opt_output}" \
      || fail "cannot set the mode of '${opt_output}'" || return
    info "${opt_output}: unchanged, ${#result[@]} entries"
    return 0
  fi
  tmp_file="$(mktemp -- "${out_dir}/.${out_base}.XXXXXXXXXX")" || tmp_file=''
  [ -n "${tmp_file}" ] || fail "cannot create a temporary file in '${out_dir}'" || return
  # cp -p gives the temporary file the mode, the ACLs and, where allowed, the
  # owner and group of the existing file. u+w lets the new content in, also
  # into a read-only file, and is taken back afterwards.
  if [ -e "${opt_output}" ] && [ -r "${opt_output}" ]; then
    # check_output ran before the DNS queries; the path may have changed since
    if [ -L "${opt_output}" ] || [ ! -f "${opt_output}" ]; then
      fail "the output '${opt_output}' is not a regular file" || return
    fi
    cp -p -- "${opt_output}" "${tmp_file}" || fail "cannot write '${tmp_file}'" || return
    if [ ! -w "${tmp_file}" ]; then
      chmod u+w -- "${tmp_file}" || fail "cannot set the mode of '${tmp_file}'" || return
      restore='u-w'
    fi
  fi
  # 2>/dev/null first: no error message of Bash's own; >| also under noclobber
  printf '%s' "${content}" 2>/dev/null >|"${tmp_file}" || fail "cannot write '${tmp_file}'" || return
  if [ -n "${opt_mode}" ]; then
    chmod -- "${opt_mode}" "${tmp_file}"
  elif [ -n "${restore}" ]; then
    chmod "${restore}" -- "${tmp_file}"
  elif [ ! -e "${opt_output}" ]; then
    chmod -- 0644 "${tmp_file}"
  fi || fail "cannot set the mode of '${tmp_file}'" || return
  mv -f -T -- "${tmp_file}" "${opt_output}" || fail "cannot rename '${tmp_file}' to '${opt_output}'" || return
  tmp_file=''
  info "${opt_output}: written, ${#result[@]} entries"
}

###
# Check the output file and its directory, and that a temporary file can be
# created there, before any DNS query.
# Globals:
#   opt_output, opt_mode - Read.
#   out_dir, out_base - Set.
#   tmp_file - Set while the trial file exists, then emptied.
# Arguments:
#   None
# Outputs:
#   Writes an error to STDERR and exits with status 1 on a problem.
check_output() {
  out_dir="${opt_output%/*}" out_base="${opt_output##*/}"
  case "${opt_output}" in */*) : "${out_dir:=/}" ;; *) out_dir='.' ;; esac
  [ -d "${out_dir}" ] || die 1 "the output directory '${out_dir}' does not exist"
  if [ ! -w "${out_dir}" ] || [ ! -x "${out_dir}" ]; then die 1 "the output directory '${out_dir}' is not writable"; fi
  if [ -z "${out_base}" ] || [ -L "${opt_output}" ] || { [ -e "${opt_output}" ] && [ ! -f "${opt_output}" ]; }; then
    die 1 "the output '${opt_output}' is not a regular file"
  fi
  if [ -z "${opt_mode}" ] && [ -e "${opt_output}" ] && [ ! -r "${opt_output}" ]; then
    die 1 "cannot read the output '${opt_output}' to keep its mode; make it readable or give --mode"
  fi
  # Created and removed now, so that a name too long for it fails before the DNS
  # queries; write_list creates it again, so a SIGKILL during them leaves none.
  tmp_file="$(mktemp -- "${out_dir}/.${out_base}.XXXXXXXXXX")" || tmp_file=''
  [ -n "${tmp_file}" ] || die 1 "cannot create a temporary file in '${out_dir}'"
  rm -f -- "${tmp_file}" || die 1 "cannot remove the temporary file '${tmp_file}'"
  tmp_file=''
}

###
# Normalize a domain given by the user and add it once.
# Globals:
#   domains, domain_seen - Extended.
# Arguments:
#   $1 - Domain.
# Outputs:
#   Writes a usage error to STDERR and exits with status 2 for an invalid
#   domain.
add_domain() {
  local domain="${1,,}"
  domain="${domain%.}"
  if ! is_hostname "${domain}"; then
    usage_error "invalid domain '${1}': expected an ASCII host name;" \
      'pass internationalized names in A-label (xn--) form'
  fi
  if [ -z "${domain_seen[${domain}]+set}" ]; then domains+=("${domain}"); fi
  domain_seen["${domain}"]='1'
}

###
# Read domains, one per line, ignoring blank lines and text after '#'.
# Globals:
#   domains, domain_seen - Extended.
# Arguments:
#   None
# Inputs:
#   Reads lines from STDIN.
# Outputs:
#   Writes a usage error to STDERR and exits with status 2 for an invalid
#   domain.
read_domain_lines() {
  local line=''
  while IFS= read -r line || [ -n "${line}" ]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    if [ -n "${line}" ]; then add_domain "${line}"; fi
  done
}

###
# Check the value of a numeric option or report a usage error.
# Arguments:
#   $1 - Option.
#   $2 - Value.
#   $3 - Minimum.
#   $4 - Maximum.
# Outputs:
#   Writes a usage error to STDERR and exits with status 2 for an invalid
#   value.
opt_number() {
  is_decimal "${2}" "${3}" "${4}" || usage_error "invalid value '${2}' for ${1}: expected a number from ${3} to ${4}"
}

###
# Parse the command line.
# Globals:
#   opt_*, domain_args, domain_files - Set.
#   PROG, VERSION - Read.
# Arguments:
#   $@ - Command-line arguments.
# Outputs:
#   Writes the help text or the version to STDOUT and exits; writes a usage
#   error to STDERR and exits with status 2.
parse_args() {
  local arg='' name='' value='' has_value=''
  while [ "$#" -gt 0 ]; do
    arg="${1}" has_value='0'
    shift
    case "${arg}" in
      --) domain_args+=("$@") && break ;;
      --*=*) name="${arg%%=*}" value="${arg#*=}" has_value='1' ;;
      --*) name="${arg}" ;;
      -[for]?*) name="${arg:0:2}" value="${arg:2}" has_value='1' ;;
      -[!-]?*) name="${arg:0:2}" && set -- "-${arg:2}" "$@" ;;
      -?) name="${arg}" ;;
      *) domain_args+=("${arg}") && continue ;;
    esac
    case "${name}" in
      -[for] | --domains-file | --output | --mode | --min-prefix[46] | --max-total[46] | \
        --min-entries | --resolver | --timeout | --tries)
        if [ "${has_value}" -eq 0 ]; then
          [ "$#" -gt 0 ] || usage_error "option '${name}' requires a value"
          value="${1}"
          shift
        fi
        ;;
      *) [ "${has_value}" -eq 0 ] || usage_error "option '${name}' takes no value" ;;
    esac
    case "${name}" in
      -f | --domains-file) domain_files+=("${value}") ;;
      -o | --output)
        [ -n "${value}" ] || usage_error 'the output file name is empty'
        [ "${value}" != '-' ] || usage_error "'-' is no output file; without --output the list goes to standard output"
        opt_output="${value}"
        ;;
      --mode)
        case "${value}" in [0-7][0-7][0-7] | [0-7][0-7][0-7][0-7]) ;; *) usage_error "invalid mode '${value}'" ;; esac
        opt_mode="${value}"
        ;;
      -4 | --ipv4-only) opt_ipv4='1' opt_family='4' ;;
      -6 | --ipv6-only) opt_ipv6='1' opt_family='6' ;;
      --cidr) opt_cidr='1' ;;
      --collapse) opt_collapse='1' ;;
      --allow-non-global) opt_non_global='1' ;;
      --min-prefix4) opt_number "${name}" "${value}" 0 32 && opt_min4="${value}" ;;
      --min-prefix6) opt_number "${name}" "${value}" 0 128 && opt_min6="${value}" ;;
      --max-total4) opt_number "${name}" "${value}" 0 32 && opt_total4="${value}" ;;
      --max-total6) opt_number "${name}" "${value}" 0 128 && opt_total6="${value}" ;;
      --min-entries) opt_number "${name}" "${value}" 0 999999999 && opt_min_entries="${value}" ;;
      -k | --keep-going) opt_keep_going='1' ;;
      --strict) opt_strict='1' ;;
      -r | --resolver)
        if ! ipv4_parse "${value}" && ! ipv6_parse "${value}" && ! is_hostname "${value%.}"; then
          usage_error "invalid resolver '${value}': expected an IP address or a host name"
        fi
        opt_resolver="${value}"
        ;;
      --timeout) opt_number "${name}" "${value}" 1 999 && opt_timeout="${value}" ;;
      --tries) opt_number "${name}" "${value}" 1 99 && opt_tries="${value}" ;;
      -q | --quiet) opt_quiet='1' ;;
      -v | --verbose) opt_verbose='1' ;;
      -h | --help)
        print_help
        exit
        ;;
      -V | --version)
        printf '%s %s\n' "${PROG}" "${VERSION}"
        exit
        ;;
      *) usage_error "unknown option '${name}'" ;;
    esac
  done
  if [ "${opt_ipv4}" -eq 1 ] && [ "${opt_ipv6}" -eq 1 ]; then usage_error 'options -4 and -6 exclude each other'; fi
  if [ -n "${opt_mode}" ] && [ -z "${opt_output}" ]; then usage_error 'option --mode needs --output'; fi
  # By default the list may cover four networks of the minimum prefix length.
  : "${opt_total4:=$((opt_min4 > 8 ? 6 : (opt_min4 > 2 ? opt_min4 - 2 : 0)))}"
  : "${opt_total6:=$((opt_min6 > 16 ? 14 : (opt_min6 > 2 ? opt_min6 - 2 : 0)))}"
}

###
# Main entry point.
# Globals:
#   SPF_GRABBER_DIG, NON_GLOBAL4, NON_GLOBAL6, domain_args, domain_files,
#   domains, result, opt_* - Read.
#   dig_bin, ng4, ng6 - Set.
#   tmp_file, dig_pid - Removed or stopped on every exit path.
# Arguments:
#   $@ - Command-line arguments.
# Outputs:
#   Writes the list to STDOUT or the output file, messages to STDERR.
# Returns:
#   Exits with a status documented in the help text.
main() {
  local domain='' file='' path='' what='' range='' skipped='0'
  # shellcheck disable=SC2016 # expanded when the stack runs
  trap_stack push 'if [ -n "${tmp_file}" ]; then rm -f -- "${tmp_file}"; fi'
  # shellcheck disable=SC2016 # expanded when the stack runs
  trap_stack push 'if [ -n "${dig_pid}" ]; then kill -- "${dig_pid}" 2>/dev/null; fi'
  parse_args "$@"
  for domain in "${domain_args[@]}"; do add_domain "${domain}"; done
  for file in "${domain_files[@]}"; do
    path="${file}" what="the domains file '${file}'"
    if [ "${file}" = '-' ]; then path='/dev/stdin' what='the domains from standard input'; fi
    if [ -d "${path}" ] || [ ! -r "${path}" ]; then usage_error "cannot read ${what}"; fi
    read_domain_lines <"${path}" || usage_error "cannot read ${what}"
  done
  [ "${#domains[@]}" -gt 0 ] || usage_error 'no domain given'
  dig_bin="${SPF_GRABBER_DIG:-dig}"
  check_cmd "${dig_bin}" \
    || die 1 "cannot run '${dig_bin}': install dig (bind9-dnsutils or bind-utils) or set SPF_GRABBER_DIG"
  if [ -n "${opt_output}" ]; then
    require_cmd 'mktemp'
    check_output
  fi
  for range in "${NON_GLOBAL4[@]}"; do
    ipv4_parse "${range%/*}"
    ng4+=("${ret} ${range#*/}")
  done
  for range in "${NON_GLOBAL6[@]}"; do
    ipv6_parse "${range%/*}"
    ng6+=("$(((ip6[0] << 32) | (ip6[1] << 16) | ip6[2])) ${range#*/}")
  done
  for domain in "${domains[@]}"; do
    if ! eval_user_domain "${domain}"; then
      [ "${opt_keep_going}" -eq 1 ] || exit 1
      err "${domain}: skipped, it contributes nothing (--keep-going)"
      skipped="$((skipped + 1))"
    fi
  done
  build_list || exit 1
  if [ "${#result[@]}" -lt "${opt_min_entries}" ]; then
    die 1 "the list has ${#result[@]} entries, fewer than --min-entries ${opt_min_entries}; nothing written"
  fi
  write_list || exit 1
  if [ "${skipped}" -gt 0 ]; then exit 3; fi
  exit 0
}

main "$@"
