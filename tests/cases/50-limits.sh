# Tests: processing limits, hard cap, depth and loops.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

###
# Publish a record of example.com with N a mechanisms, one DNS lookup each.
# Globals:
#   FAKE_DIG_ZONE - Extended.
# Arguments:
#   $1 - N.
lookup_zone() {
  local n='' terms=''
  for ((n = 1; n <= ${1}; n++)); do
    terms+="a:h${n}.example.net "
    printf 'h%d.example.net A 45.67.89.%d\nh%d.example.net AAAA 2a0f:1234::%d\n' "${n}" "${n}" "${n}" "${n}" | zone
  done
  record "v=spf1 ${terms}-all"
}

begin 'limits: 10 DNS lookups are within the limit'
lookup_zone 10
run example.com
expect_rc 0
expect_no_err 'DNS lookups'
end

begin 'limits: more than 10 DNS lookups warn by default'
lookup_zone 11
run example.com
expect_rc 0
expect_err "example.com: more than 10 DNS lookups (RFC 7208 section 4.6.4); SPF checkers may answer permerror"
expect_err_count 1 'more than 10 DNS lookups'
read -r -a lines <<<"$(printf '45.67.89.%d ' {1..11}) $(printf '2a0f:1234::%d ' {1..11})"
expect_out "${lines[@]}"
end

begin 'limits: more than 10 DNS lookups fail with --strict'
lookup_zone 11
run --strict example.com
expect_rc 1
expect_out
expect_err 'more than 10 DNS lookups (RFC 7208 section 4.6.4), a permanent failure with --strict'
end

begin 'limits: terms skipped for a macro count as lookups, like the looked-up exclusions'
policy='v=spf1 a:%{l}.x mx:%{l}.x include:%{l}.x exists:%{i}.x ptr -a ~mx ?include:%{l}.example.net'
policy+=' -exists:x -ptr:x a:%{s} ip4:45.67.89.4 ~all'
record "${policy}"
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err 'more than 10 DNS lookups'
end

begin 'limits: void lookups of mechanisms that do not pass count'
record 'v=spf1 -a:v1.example.net ~mx:v2.example.net ?a:v3.example.net ip4:45.67.89.4 -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err 'example.com: more than 2 void lookups (RFC 7208 section 4.6.4)'
end

begin 'limits: two void lookups are within the limit'
record 'v=spf1 a:void1.example.net a:void2.example.net ip4:45.67.89.4 -all'
run example.com
expect_rc 0
expect_no_err 'void lookups'
end

begin 'limits: more than 2 void lookups warn by default and fail with --strict'
record 'v=spf1 a:void1.example.net mx:void2.example.net a:void3.example.net ip4:45.67.89.4 -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err 'example.com: more than 2 void lookups (RFC 7208 section 4.6.4)'
expect_no_err 'senders (RFC'
run --strict example.com
expect_rc 1
expect_err 'more than 2 void lookups (RFC 7208 section 4.6.4), a permanent failure with --strict'
end

begin 'limits: void lookups count per address family'
zone <<'EOF'
example.com TXT "v=spf1 a:h1.example.net a:h2.example.net a:h3.example.net -all"
h1.example.net A 45.67.89.1
h2.example.net A 45.67.89.2
h3.example.net A 45.67.89.3
EOF
run example.com
expect_rc 0
expect_out '45.67.89.1' '45.67.89.2' '45.67.89.3'
expect_err 'example.com: more than 2 void lookups for IPv6 senders (RFC 7208 section 4.6.4)'
expect_err_count 1 'void lookups'
end

begin 'limits: each address family that exceeds the void lookup limit gets its warning'
policy='v=spf1 a:h1.example.net a:h2.example.net a:h3.example.net'
policy+=' a:h4.example.net a:h5.example.net a:h6.example.net -all'
record "${policy}"
zone <<'EOF'
h1.example.net AAAA 2a0f:1234::1
h2.example.net AAAA 2a0f:1234::2
h3.example.net AAAA 2a0f:1234::3
h4.example.net A 45.67.89.4
h5.example.net A 45.67.89.5
h6.example.net A 45.67.89.6
EOF
run example.com
expect_rc 0
expect_err 'example.com: more than 2 void lookups for IPv4 senders (RFC 7208 section 4.6.4)'
expect_err 'example.com: more than 2 void lookups for IPv6 senders (RFC 7208 section 4.6.4)'
expect_err_count 2 'void lookups'
run --strict example.com
expect_rc 1
expect_err 'more than 2 void lookups for IPv4 senders (RFC 7208 section 4.6.4), a permanent failure with --strict'
expect_no_err 'IPv6 senders'
end

begin 'limits: an include reached twice is evaluated once and counted twice'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.net include:_spf.example.net -all"
_spf.example.net TXT "v=spf1 a:h1.example.net a:h2.example.net -all"
h1.example.net A 45.67.89.1
h2.example.net A 45.67.89.2
EOF
run -v example.com
expect_rc 0
expect_out '45.67.89.1' '45.67.89.2'
expect_err 'example.com: 2 network(s), 6 DNS lookup(s)' 'evaluated before, its 2 DNS lookup(s) count again'
expect_queries 1 '_spf.example.net. TXT'
expect_err_count 1 'SPF record: v=spf1 a:h1.example.net'
end

###
# Publish a chain of N includes below example.com, ending in one network.
# Globals:
#   FAKE_DIG_ZONE - Extended.
# Arguments:
#   $1 - N.
chain_zone() {
  local n=''
  record 'v=spf1 include:d1.example.net -all'
  for ((n = 1; n < ${1}; n++)); do
    printf 'd%d.example.net TXT "v=spf1 include:d%d.example.net -all"\n' "${n}" "$((n + 1))" | zone
  done
  printf 'd%d.example.net TXT "v=spf1 ip4:45.67.89.4 -all"\n' "${1}" | zone
}

begin 'limits: a recursion depth of 20 is allowed'
chain_zone 20
run -q example.com
expect_rc 0
expect_out '45.67.89.4'
end

begin 'limits: a recursion depth of 21 is a permanent failure, also without --strict'
chain_zone 21
run -q example.com
expect_rc 1
expect_out
expect_err 'include:d21.example.net: recursion deeper than 20 levels'
end

begin 'limits: more than 100 MX names in total fail even without --strict'
{
  printf 'example.com TXT "v=spf1 mx -all"\n'
  for n in {1..101}; do printf 'example.com MX 10 mx%d.example.net.\n' "${n}"; done
} | zone
run -q example.com
expect_rc 1
expect_err 'example.com: more than 100 MX names'
expect_query_count 2
end
