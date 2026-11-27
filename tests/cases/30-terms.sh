# Tests: every term of an SPF record.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

begin 'all: +all is a permanent failure'
record 'v=spf1 ip4:45.67.89.4 +all'
run example.com
expect_rc 1
expect_out
expect_err "example.com: '+all' authorizes every address, which cannot be a list"
end

begin 'all: a bare all is a permanent failure'
record 'v=spf1 ip4:45.67.89.4 all'
run example.com
expect_rc 1
expect_err "'all' authorizes every address"
end

for qualifier in '-' '~' '?'; do
  begin "all: ${qualifier}all ends the evaluation, later terms and redirect are ignored"
  record "v=spf1 ip4:45.67.89.4 ${qualifier}all ip4:45.67.89.5 a:www.example.com redirect=_spf.example.net"
  run example.com
  expect_rc 0
  expect_out '45.67.89.4'
  expect_query_count 1
  end
done

begin 'ip4 and ip6 with and without prefix length'
record 'v=spf1 ip4:45.67.89.4 ip4:45.67.88.0/23 ip6:2a0f:1234::25 ip6:2a0f:1234:5678::/48 -all'
run example.com
expect_rc 0
expect_out '45.67.88.0/23' '45.67.89.4' '2a0f:1234::25' '2a0f:1234:5678::/48'
end

while IFS='|' read -r term expected; do
  begin "a: ${term}"
  zone <<EOF
example.com TXT "v=spf1 ${term} -all"
example.com A 45.67.89.4
example.com AAAA 2a0f:1234:5678:9abc::4
host.example.net A 81.2.69.144
host.example.net AAAA 2a0f:4321:1:2::144
EOF
  run example.com
  expect_rc 0
  read -r -a lines <<<"${expected}"
  expect_out "${lines[@]}"
  end
done <<'EOF'
a|45.67.89.4 2a0f:1234:5678:9abc::4
a:host.example.net|81.2.69.144 2a0f:4321:1:2::144
a/24|45.67.89.0/24 2a0f:1234:5678:9abc::4
a//64|45.67.89.4 2a0f:1234:5678:9abc::/64
a/24//64|45.67.89.0/24 2a0f:1234:5678:9abc::/64
a:host.example.net/16//32|81.2.0.0/16 2a0f:4321::/32
A:HOST.EXAMPLE.NET.|81.2.69.144 2a0f:4321:1:2::144
EOF

while IFS='|' read -r term expected; do
  begin "mx: ${term}"
  zone <<EOF
example.com TXT "v=spf1 ${term} -all"
example.com MX 10 mail.example.com.
mail.example.com A 45.67.89.25
mail.example.com AAAA 2a0f:1234:5678::25
example.net MX 10 mx.example.net.
mx.example.net A 81.2.69.25
EOF
  run example.com
  expect_rc 0
  read -r -a lines <<<"${expected}"
  expect_out "${lines[@]}"
  end
done <<'EOF'
mx|45.67.89.25 2a0f:1234:5678::25
mx:example.net|81.2.69.25
mx/24//64|45.67.89.0/24 2a0f:1234:5678::/64
EOF

begin 'mx: a null MX yields nothing'
zone <<'EOF'
example.com TXT "v=spf1 mx ip4:45.67.89.4 -all"
example.com MX 0 .
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_query_count 2
end

begin 'mx: more than 10 MX names is a limit violation, a warning by default'
{
  printf 'example.com TXT "v=spf1 mx -all"\n'
  for n in 1 2 3 4 5 6 7 8 9 10 11; do
    printf 'example.com MX 10 mx%d.example.com.\nmx%d.example.com A 45.67.89.%d\n' "${n}" "${n}" "${n}"
  done
} | zone
run example.com
expect_rc 0
expect_err "'mx' has more than 10 MX names"
read -r -a lines <<<"$(printf '45.67.89.%d ' 1 2 3 4 5 6 7 8 9 10 11)"
expect_out "${lines[@]}"
run --strict example.com
expect_rc 1
expect_err "'mx' has more than 10 MX names (RFC 7208 section 4.6.4), a permanent failure with --strict"
end

begin 'include: the networks of the target are added'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 include:_spf.example.net -all"
_spf.example.net TXT "v=spf1 ip4:81.2.69.0/24 ip6:2a0f:4321::/32 ~all"
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4' '81.2.69.0/24' '2a0f:4321::/32'
end

begin 'include: a target without SPF record is a permanent failure'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.net -all"
_spf.example.net TXT "some other text"
EOF
run example.com
expect_rc 1
expect_err 'example.com > include:_spf.example.net: no SPF record found'
end

begin 'include: a target that does not exist is a permanent failure'
record 'v=spf1 include:_spf.example.net -all'
run example.com
expect_rc 1
expect_err 'example.com > include:_spf.example.net: no SPF record found'
end

for term in 'ptr' 'ptr:example.net'; do
  begin "ptr: '${term}' cannot be enumerated, warns and adds nothing"
  record "v=spf1 ${term} ip4:45.67.89.4 -all"
  run example.com
  expect_rc 0
  expect_out '45.67.89.4'
  expect_err "'${term}' cannot be enumerated"
  expect_query_count 1
  end
done

for term in 'ptr' 'a:%{l}.example.net' 'exists:%{i}._spf.example.net' 'include:%{h}._spf.example.net' \
  'mx:%{p}.example.net'; do
  begin "--strict: '${term}', which cannot be listed, fails the domain"
  record "v=spf1 ip4:45.67.89.4 ${term} -all"
  run --strict example.com
  expect_rc 1
  expect_out
  expect_err "example.com: '${term}' "
  expect_err ', a permanent failure with --strict'
  end
done

begin '--strict: a redirect that needs a concrete sender fails the domain'
record 'v=spf1 ip4:45.67.89.4 redirect=%{s}'
run --strict example.com
expect_rc 1
expect_err "example.com: 'redirect=%{s}' needs a concrete sender for its macro, a permanent failure with --strict"
end

begin '--strict: such terms that do not pass are skipped'
record 'v=spf1 -ptr ~a:%{l}.example.net ?exists:%{i}._spf.example.net ip4:45.67.89.4 -all'
run --strict example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err_count 1 'the list may be broader than the policy'
expect_no_err 'error'
end

begin '--strict with --keep-going: a domain with such a term is skipped'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 ptr -all"
example.net TXT "v=spf1 ip4:81.2.69.0/24 -all"
EOF
run --strict --keep-going example.com example.net
expect_rc 3
expect_out '81.2.69.0/24'
expect_err "example.com: 'ptr' cannot be enumerated, a permanent failure with --strict"
end

begin 'exists: a name without an A record matches no sender and adds nothing'
record 'v=spf1 exists:check.example.net ip4:45.67.89.4 -all'
printf '%s\n' 'check.example.net AAAA 2a0f:1234::1' | zone
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_no_err 'exists'
expect_queries 1 'check.example.net. A'
expect_query_count 2
end

begin 'exists: a passing name with an A record authorizes every address and fails'
record 'v=spf1 ip4:45.67.89.4 exists:check.example.net -all'
printf '%s\n' 'check.example.net A 127.0.0.2' | zone
run example.com
expect_rc 1
expect_out
expect_err "example.com: 'exists:check.example.net' authorizes every address, which cannot be a list"
end

begin 'exists: a matching name that does not pass ends the record'
policy='v=spf1 ip4:45.67.89.4 -exists:%{d}.block.example.net ip4:45.67.89.5 include:_spf.example.net'
policy+=' redirect=_spf.example.org'
record "${policy}"
printf '%s\n' 'example.com.block.example.net A 127.0.0.2' | zone
run -v example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err "'-exists:%{d}.block.example.net' matches every sender and ends the record"
expect_no_err 'broader'
expect_query_count 2
end

begin 'exists: a passing name with an A record in an include fails the domain'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 include:_spf.example.net -all"
_spf.example.net TXT "v=spf1 exists:allow.example.net -all"
allow.example.net A 127.0.0.2
EOF
run example.com
expect_rc 1
expect_err "example.com > include:_spf.example.net: 'exists:allow.example.net' authorizes every address"
end

begin 'exists: a matching name that does not pass ends only the record of its include'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.net ip4:45.67.89.6 -all"
_spf.example.net TXT "v=spf1 ip4:45.67.89.4 ~exists:block.example.net ip4:45.67.89.5 -all"
block.example.net A 127.0.0.2
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4' '45.67.89.6'
end

begin 'exists: a name that does not match and does not pass excludes nothing'
record 'v=spf1 ?exists:%{o}.block.example.net ip4:45.67.89.5 -all'
run example.com
expect_rc 0
expect_out '45.67.89.5'
expect_no_err 'broader'
expect_queries 1 'example.com.block.example.net. A'
end

begin 'exists: a name that needs a concrete sender warns and adds nothing'
record 'v=spf1 exists:%{i}._spf.example.net ip4:45.67.89.4 -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err "'exists:%{i}._spf.example.net' needs a concrete sender for its macro, it adds nothing"
expect_query_count 1
end

begin 'exists: one that needs a concrete sender and does not pass may make the list broader'
record 'v=spf1 -exists:%{i}._spf.example.net ip4:45.67.89.4 -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err "'-exists:%{i}._spf.example.net' precedes 'ip4:45.67.89.4': the list may be broader than the policy"
expect_query_count 1
end

begin 'exists: names without an A record are void lookups'
policy='v=spf1 exists:v1.example.net exists:v2.example.net -exists:v3.example.net ip4:45.67.89.4 -all'
record "${policy}"
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_err 'example.com: more than 2 void lookups (RFC 7208 section 4.6.4)'
end

begin 'redirect: used when the record has no all'
zone <<'EOF'
example.com TXT "v=spf1 redirect=_spf.example.net ip4:45.67.89.4"
_spf.example.net TXT "v=spf1 ip4:81.2.69.0/24 -all"
EOF
run -v example.com
expect_rc 0
expect_out '45.67.89.4' '81.2.69.0/24'
expect_err 'example.com > redirect=_spf.example.net: SPF record: v=spf1 ip4:81.2.69.0/24 -all'
end

begin 'redirect: a target without SPF record is a permanent failure'
zone <<'EOF'
example.com TXT "v=spf1 redirect=_spf.example.net"
_spf.example.net A 45.67.89.4
EOF
run example.com
expect_rc 1
expect_err 'example.com > redirect=_spf.example.net: no SPF record found'
end

begin 'redirect: two redirect modifiers are a permanent failure'
record 'v=spf1 redirect=a.example.net redirect=b.example.net'
run example.com
expect_rc 1
expect_err 'example.com: more than one redirect modifier'
end

begin 'redirect: a and mx use the redirect target as current domain'
zone <<'EOF'
example.com TXT "v=spf1 redirect=_spf.example.net"
example.com A 81.2.69.144
_spf.example.net TXT "v=spf1 a -all"
_spf.example.net A 45.67.89.4
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4'
end

begin 'exp and unknown modifiers are ignored'
record 'v=spf1 exp=explain.%{d} foo=bar x-y.z=%{i} ip4:45.67.89.4 -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_query_count 1
end

for term in foo ip4 ip6 include exists a: mx: ip4: ip6: include: exists: ptr: redirect= + - allx \
  a:host.example.net/33 a//129 a/08 a/ a:/24 a://64 mx/33 mx//0128 ip4:45.67.89.4/ \
  'a:host/example.net' 'include:a..b' 'include:_spf.example.net/24' '=x' 'ip4:45.67.89.4=x'; do
  begin "anything else: '${term}' is a syntax error"
  record "v=spf1 ip4:45.67.89.4 ${term} -all"
  run example.com
  expect_rc 1
  expect_out
  expect_err "spf-grabber: error: example.com: syntax error in term '${term}'"
  end
done

begin 'a syntax error after all still fails the record'
record 'v=spf1 ip4:45.67.89.4 -all foo'
run example.com
expect_rc 1
expect_err "syntax error in term 'foo'"
end

begin 'error messages name the chain that led to the failing record'
zone <<'EOF'
example.com TXT "v=spf1 include:a.example.net -all"
a.example.net TXT "v=spf1 redirect=b.example.org"
b.example.org TXT "v=spf1 bogus"
EOF
run example.com
expect_rc 1
chain='example.com > include:a.example.net > redirect=b.example.org'
expect_err "spf-grabber: error: ${chain}: syntax error in term 'bogus'"
end

begin 'limits: redirect counts as a DNS lookup'
{
  printf 'example.com TXT "v=spf1 %sredirect=_spf.example.net"\n' "$(printf 'a:h%d.example.net ' {1..10})"
  for n in {1..10}; do
    printf 'h%d.example.net A 45.67.89.%d\nh%d.example.net AAAA 2a0f:1234::%d\n' "${n}" "${n}" "${n}" "${n}"
  done
  printf '_spf.example.net TXT "v=spf1 ip4:45.67.89.4 -all"\n'
} | zone
run --strict example.com
expect_rc 1
expect_err 'more than 10 DNS lookups (RFC 7208 section 4.6.4), a permanent failure with --strict'
expect_no_err 'void lookups'
end
