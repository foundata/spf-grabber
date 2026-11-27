# Tests: record selection, TXT format, DNS and macros.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

begin 'record selection: no SPF record is a permanent failure'
zone <<'EOF'
example.com TXT "google-site-verification=abc"
example.com TXT "v=spf10 ip4:45.67.89.4"
example.com TXT "v=spf2.0/pra ip4:45.67.89.5"
EOF
run example.com
expect_rc 1
expect_err 'example.com: no SPF record found'
end

begin 'record selection: a domain that does not exist has no SPF record'
run example.com
expect_rc 1
expect_err 'example.com: no SPF record found'
end

begin 'record selection: two SPF records are a permanent failure'
record 'v=spf1 ip4:45.67.89.4 -all'
record 'v=spf1 ip4:45.67.89.5 -all'
run example.com
expect_rc 1
expect_err 'example.com: 2 SPF records found, only one is allowed'
end

begin 'record selection: v=spf10 and v=spf2.0 records are not SPF records'
zone <<'EOF'
example.com TXT "v=spf10 ip4:45.67.89.5"
example.com TXT "v=spf2.0/pra ip4:45.67.89.6"
example.com TXT "v=spf1 ip4:45.67.89.4 -all"
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4'
end

begin 'record selection: version and terms are case-insensitive'
record 'V=SPF1 IP4:45.67.89.4 Ip6:2A0F:1234::/32 -ALL'
run example.com
expect_rc 0
expect_out '45.67.89.4' '2a0f:1234::/32'
end

begin 'record selection: terms are separated by one or more spaces'
record 'v=spf1   ip4:45.67.89.4    ip4:45.67.89.5 -all'
run example.com
expect_rc 0
expect_out '45.67.89.4' '45.67.89.5'
end

begin 'record selection: an empty policy with --min-entries 0'
record 'v=spf1'
run --min-entries 0 example.com
expect_rc 0
expect_out
end

begin 'TXT format: \DDD decimal escapes are decoded'
zone <<'EOF'
example.com TXT "v=spf1\032ip4:45.67.89.\0535 -all"
EOF
run example.com
expect_rc 0
expect_out '45.67.89.55'
end

begin 'TXT format: \" and \\ escapes are decoded'
zone <<'EOF'
example.com TXT "v=spf1 x\"y\\z"
EOF
run example.com
expect_rc 1
expect_err "syntax error in term 'x\"y\\z'"
end

begin 'TXT format: non-printable bytes stay escaped and fail the term'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4\009 -all"
EOF
run example.com
expect_rc 1
expect_err "syntax error in term 'ip4:45.67.89.4\\009'"
end

begin 'DNS: CNAME records in the answer section are followed by type'
zone <<'EOF'
example.com CNAME spf.example.net.
spf.example.net TXT "v=spf1 a:mail.example.com -all"
mail.example.com CNAME host.example.org.
host.example.org A 45.67.89.25
EOF
run example.com
expect_rc 0
expect_out '45.67.89.25'
end

begin 'DNS: dig gets the timeout, tries and resolver options'
simple_zone
run --timeout 7 --tries=2 -r 192.0.2.53 example.com
expect_rc 0
slurp "${FAKE_DIG_ARGS}"
if [ "${ret}" != $'time=7 tries=2 server=192.0.2.53\n' ]; then problem "dig arguments: ${ret}"; fi
run example.com
slurp "${FAKE_DIG_ARGS}"
if [ "${ret}" != $'time=7 tries=2 server=192.0.2.53\ntime=5 tries=3 server=\n' ]; then
  problem "dig arguments: ${ret}"
fi
end

begin 'DNS: every answer is cached for the run'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.org a:mail.example.org -all"
example.net TXT "v=spf1 include:_spf.example.org mx -all"
example.net MX 10 mail.example.org.
_spf.example.org TXT "v=spf1 a:mail.example.org ip4:81.2.69.0/24 -all"
mail.example.org A 45.67.89.25
EOF
run example.com example.net EXAMPLE.COM. example.com
expect_rc 0
expect_out '45.67.89.25' '81.2.69.0/24'
for query in 'example.com. TXT' 'example.net. TXT' 'example.net. MX' '_spf.example.org. TXT' \
  'mail.example.org. A' 'mail.example.org. AAAA'; do
  expect_queries 1 "${query}"
done
expect_query_count 6
end

################################################################################
# Macros
################################################################################

begin 'macros: %{d} expands to the current domain'
zone <<'EOF'
example.com TXT "v=spf1 a:mail.%{d} include:_spf.example.net -all"
mail.example.com A 45.67.89.25
_spf.example.net TXT "v=spf1 a:mx.%{d} -all"
mx._spf.example.net A 81.2.69.25
EOF
run example.com
expect_rc 0
expect_out '45.67.89.25' '81.2.69.25'
end

for spec in 'x%%y.example.com' 'x%_y.example.com' 'x%-y.example.com'; do
  begin "macros: '${spec}' expands to a name that is no host name"
  record "v=spf1 ip4:45.67.89.4 a:${spec} -all"
  run example.com
  expect_rc 1
  expect_err "syntax error in term 'a:${spec}'"
  end
done

for term in 'include:%{l}._spf.example.net' 'a:%{s}' 'mx:%{h}.example.net' 'include:%{ir}.%{v}._spf.%{d2}' \
  'a:%{H}' 'redirect=%{l}.%{o}' 'mx:%{p}' 'include:%{lr-}.example.net'; do
  begin "macros: '${term}' needs a concrete sender, warns and adds nothing"
  record "v=spf1 ip4:45.67.89.4 ${term}"
  run example.com
  expect_rc 0
  expect_out '45.67.89.4'
  expect_err "'${term}' needs a concrete sender for its macro, it adds nothing"
  expect_query_count 1
  end
done

begin 'macros: %{o} expands to the domain given on the command line, also in an include'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.net -all"
_spf.example.net TXT "v=spf1 a:mail.%{o} a:%{d}.%{o1} a:%{or}.example.net a:x.%{O} -all"
mail.example.com A 45.67.89.25
_spf.example.net.com A 81.2.69.25
com.example.example.net A 81.2.69.26
x.example.com A 81.2.69.27
EOF
run example.com
expect_rc 0
expect_out '45.67.89.25' '81.2.69.25' '81.2.69.26' '81.2.69.27'
expect_no_err 'concrete sender'
end

begin 'macros: a:%{v} is looked up once per address family, in-addr for IPv4 and ip6 for IPv6'
zone <<'EOF'
example.com TXT "v=spf1 a:%{v}.example.net mx:%{V}.example.org -all"
in-addr.example.net A 45.67.89.4
in-addr.example.net AAAA 2a0f:1234::4
ip6.example.net A 81.2.69.6
ip6.example.net AAAA 2a0f:1234::6
in-addr.example.org MX 10 mx4.example.org.
ip6.example.org MX 10 mx6.example.org.
mx4.example.org A 45.67.89.25
mx4.example.org AAAA 2a0f:1234::25
mx6.example.org A 81.2.69.26
mx6.example.org AAAA 2a0f:1234::26
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4' '45.67.89.25' '2a0f:1234::6' '2a0f:1234::26'
expect_no_err 'concrete sender'
expect_queries 1 'in-addr.example.net. A'
expect_queries 1 'ip6.example.net. AAAA'
expect_queries 0 'in-addr.example.net. AAAA'
expect_queries 0 'ip6.example.net. A'
expect_queries 0 'mx4.example.org. AAAA'
expect_queries 0 'mx6.example.org. A'
end

begin 'macros: include:%{v} keeps only the networks of the family that reads the target'
zone <<'EOF'
example.com TXT "v=spf1 include:%{v}._spf.example.net -all"
in-addr._spf.example.net TXT "v=spf1 ip4:45.67.89.0/24 ip6:2a0f:1::/32 -all"
ip6._spf.example.net TXT "v=spf1 ip4:81.2.69.0/24 ip6:2a0f:4321::/32 -all"
EOF
run -v example.com
expect_rc 0
expect_out '45.67.89.0/24' '2a0f:4321::/32'
expect_err "example.com > include:in-addr._spf.example.net: 'ip6:2a0f:1::/32' skipped, only IPv4 senders reach it"
expect_err "example.com > include:ip6._spf.example.net: 'ip4:81.2.69.0/24' skipped, only IPv6 senders reach it"
end

begin 'macros: a target read for one family through %{v} is read again for the other'
zone <<'EOF'
example.com TXT "v=spf1 include:%{v}._spf.example.net include:in-addr._spf.example.net include:ip6._spf.example.net -all"
in-addr._spf.example.net TXT "v=spf1 ip4:45.67.89.0/24 ip6:2a0f:1::/32 -all"
ip6._spf.example.net TXT "v=spf1 ip4:81.2.69.0/24 ip6:2a0f:4321::/32 -all"
EOF
run -v example.com
expect_rc 0
expect_out '45.67.89.0/24' '81.2.69.0/24' '2a0f:1::/32' '2a0f:4321::/32'
expect_queries 1 'in-addr._spf.example.net. TXT'
expect_err_count 2 'SPF record: v=spf1 ip4:45.67.89.0/24'
end

begin 'macros: redirect=%{v} reads one target per address family'
zone <<'EOF'
example.com TXT "v=spf1 redirect=%{v}._spf.example.net"
in-addr._spf.example.net TXT "v=spf1 ip4:45.67.89.0/24 -all"
ip6._spf.example.net TXT "v=spf1 ip6:2a0f:4321::/32 -all"
EOF
run example.com
expect_rc 0
expect_out '45.67.89.0/24' '2a0f:4321::/32'
end

begin 'macros: an exists:%{v} that matches one family ends the record for that family only'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.1 -exists:%{v}.block.example.net ip4:45.67.89.4 ip6:2a0f:1234::1 -all"
ip6.block.example.net A 127.0.0.2
EOF
run -v example.com
expect_rc 0
expect_out '45.67.89.1' '45.67.89.4'
expect_queries 1 'in-addr.block.example.net. A'
expect_queries 1 'ip6.block.example.net. A'
expect_err "'-exists:%{v}.block.example.net' matches every IPv6 sender and ends the record for them"
expect_err "'ip6:2a0f:1234::1' skipped, only IPv4 senders reach it"
end

begin 'macros: an exists:%{v} that passes for one family authorizes every address of it and fails'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.1 exists:%{v}.allow.example.net -all"
in-addr.allow.example.net A 127.0.0.2
EOF
run example.com
expect_rc 1
expect_err "'exists:%{v}.allow.example.net' authorizes every IPv4 address, which cannot be a list"
end

begin 'macros: the lookups behind %{v} count for their address family only'
policy='v=spf1'
for n in 1 2 3 4 5 6 7 8 9 10; do
  policy+=" a:h${n}.example.net"
  printf 'h%d.example.net A 45.67.89.%d\n' "${n}" "${n}" | zone
done
zone <<EOF
example.com TXT "v=spf1 include:%{v}._spf.example.net -all"
in-addr._spf.example.net TXT "${policy} -all"
ip6._spf.example.net TXT "v=spf1 ip6:2a0f:4321::/32 -all"
EOF
run -v example.com
expect_rc 0
expect_err 'example.com > include:in-addr._spf.example.net: more than 10 DNS lookups for IPv4 senders (RFC 7208 section 4.6.4)'
expect_err 'example.com: 11 network(s), 11 DNS lookup(s) for IPv4 senders, 1 for IPv6 senders'
expect_no_err 'void lookups'
run --strict example.com
expect_rc 1
expect_err 'more than 10 DNS lookups for IPv4 senders (RFC 7208 section 4.6.4), a permanent failure with --strict'
end

begin 'macros: void lookups behind %{v} count for their address family only'
policy='v=spf1 a:%{v}.h1.example.net a:%{v}.h2.example.net a:%{v}.h3.example.net -all'
record "${policy}"
zone <<'EOF'
ip6.h1.example.net AAAA 2a0f:1234::1
ip6.h2.example.net AAAA 2a0f:1234::2
ip6.h3.example.net AAAA 2a0f:1234::3
EOF
run example.com
expect_rc 0
expect_out '2a0f:1234::1' '2a0f:1234::2' '2a0f:1234::3'
expect_err 'example.com: more than 2 void lookups for IPv4 senders (RFC 7208 section 4.6.4)'
expect_err_count 1 'void lookups'
end

begin 'macros: after an exists ended one family, %{v} expands for the other only'
zone <<'EOF'
example.com TXT "v=spf1 -exists:%{v}.block.example.net a:%{v}.example.net -all"
ip6.block.example.net A 127.0.0.2
in-addr.example.net A 45.67.89.4
ip6.example.net AAAA 2a0f:1234::6
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_queries 1 'in-addr.example.net. A'
expect_queries 0 'ip6.example.net. AAAA'
end

begin 'macros: a target read for both families serves a later %{v} term without a new read'
zone <<'EOF'
example.com TXT "v=spf1 include:in-addr._spf.example.net include:%{v}._spf.example.net -all"
in-addr._spf.example.net TXT "v=spf1 a:h1.example.net a:h2.example.net ip4:45.67.89.0/24 ip6:2a0f:1::/32 -all"
ip6._spf.example.net TXT "v=spf1 ip6:2a0f:4321::/32 -all"
h1.example.net A 45.67.89.1
h2.example.net A 45.67.89.2
EOF
run -v example.com
expect_rc 0
expect_out '45.67.89.0/24' '45.67.89.1' '45.67.89.2' '2a0f:1::/32' '2a0f:4321::/32'
expect_err_count 1 'SPF record: v=spf1 a:h1.example.net'
expect_err 'include:in-addr._spf.example.net: evaluated before, its 2 DNS lookup(s) count again'
expect_err 'example.com: 5 network(s), 6 DNS lookup(s) for IPv4 senders, 4 for IPv6 senders'
end

begin 'macros: the MX name limit behind %{v} names its address family'
record 'v=spf1 mx:%{v}.example.org -all'
for n in 1 2 3 4 5 6 7 8 9 10 11; do
  printf 'in-addr.example.org MX 10 mx%d.example.org.\nmx%d.example.org A 45.67.89.%d\n' "${n}" "${n}" "${n}" | zone
done
printf '%s\n' 'ip6.example.org MX 10 mx6.example.net.' 'mx6.example.net AAAA 2a0f:1234::6' | zone
run example.com
expect_rc 0
expect_err "example.com: 'mx:%{v}.example.org' has more than 10 MX names for IPv4 senders (RFC 7208 section 4.6.4)"
expect_err_count 1 'MX names'
end

begin 'macros: the hard cap of 100 lookups counts both families together'
policy='v=spf1'
for n in {1..55}; do policy+=" a:h${n}.example.net"; done
zone <<EOF
example.com TXT "v=spf1 include:%{v}._spf.example.net -all"
in-addr._spf.example.net TXT "${policy} -all"
ip6._spf.example.net TXT "${policy} -all"
EOF
run -q example.com
expect_rc 1
expect_err 'more than 100 DNS lookups'
end

begin 'macros: redirect=%{o} in the record of the domain given is a loop'
record 'v=spf1 ip4:45.67.89.4 redirect=%{o}'
run example.com
expect_rc 1
expect_err 'example.com > redirect=example.com: loop, example.com is already being evaluated'
end

for term in 'a:%x.example.com' 'a:%{x}.example.com' 'a:%{d' 'include:%{c}.example.com' 'a:%' 'exists:%{i'; do
  begin "macros: '${term}' is a syntax error"
  record "v=spf1 ${term} -all"
  run example.com
  expect_rc 1
  expect_err "syntax error in term '${term}'"
  end
done

begin 'macros: a name longer than 253 characters is truncated from the left'
label="$(printf 'a%.0s' {1..60})"
long="${label}.${label}.${label}.${label}.test"
printf '%s TXT "v=spf1 a:aaaa.bbbb.%%{d} -all"\n' "${long}" | zone
printf 'bbbb.%s A 45.67.89.4\n' "${long}" | zone
run "${long}"
expect_rc 0
expect_out '45.67.89.4'
expect_queries 1 "bbbb.${long}. A"
end

begin 'macros: %{d} with transformers and %{D} depend only on the current domain'
zone <<'EOF'
mail.example.com TXT "v=spf1 include:_spf.%{d2} a:%{D} a:%{d2r}.example.net a:x.%{dr} -all"
_spf.example.com TXT "v=spf1 ip4:45.67.89.0/24 -all"
mail.example.com A 81.2.69.144
example.mail.example.net A 81.2.69.145
x.com.example.mail A 81.2.69.146
EOF
run mail.example.com
expect_rc 0
expect_out '45.67.89.0/24' '81.2.69.144' '81.2.69.145' '81.2.69.146'
expect_no_err 'concrete sender'
end

begin 'macros: %{d0} is a syntax error'
for digits in 0 00 000000; do
  : >"${FAKE_DIG_ZONE}"
  record "v=spf1 a:%{d${digits}}.example.net -all"
  run example.com
  expect_rc 1
  expect_err "syntax error in term 'a:%{d${digits}}.example.net'"
done
end

begin 'macros: a transformer with thousands of digits is expanded quickly'
printf -v digits '%08000d' 2
record "v=spf1 a:x.%{d${digits}} ip4:45.67.89.4 -all"
printf '%s\n' 'x.example.com A 81.2.69.144' | zone
start="${SECONDS}"
run example.com
expect_rc 0
expect_out '45.67.89.4' '81.2.69.144'
if [ "$((SECONDS - start))" -ge 2 ]; then problem 'the expansion took 2 seconds or more'; fi
end

begin 'macros: any number of digits, leading zeros do not count'
zone <<'EOF'
mail.example.com TXT "v=spf1 a:x.%{d1000} a:y.%{d0002} a:z.%{d00000000000000000001} -all"
x.mail.example.com A 81.2.69.144
y.example.com A 81.2.69.145
z.com A 81.2.69.146
EOF
run mail.example.com
expect_rc 0
expect_out '81.2.69.144' '81.2.69.145' '81.2.69.146'
end
