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
