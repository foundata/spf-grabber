# Tests: the seven defects of the earlier approach.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

begin 'defect 1: character-strings of a TXT record are joined without separator'
zone <<'EOF'
example.com TXT "v=spf1 ip4:141.1" "46.0.0/16 ip4:184" ".105.0.0/16 ip4:20" "7.46.0.0/16 ip6:2a01:4f8:22" "0::/44 -all"
EOF
run example.com
expect_rc 0
expect_out '141.146.0.0/16' '184.105.0.0/16' '207.46.0.0/16' '2a01:4f8:220::/44'
end

begin 'defect 1: a string boundary inside a mechanism name'
zone <<'EOF'
example.com TXT "v=spf1 inc" "lude:_spf.example.net -all"
_spf.example.net TXT "v=spf1 ip4:45.67.89.4 -all"
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4'
end

begin 'defect 1: the captured multi-string record of real dig output'
zone <<'EOF'
captured.example.com TXT !RAW dig-txt-multistring.out
EOF
run captured.example.com
expect_rc 0
expect_out 20.51.6.32/30 20.59.80.4/30 20.69.8.108/30 20.83.222.104/30 20.88.157.184/30 \
  20.97.34.220/30 20.98.148.156/30 20.98.194.68/30 20.105.209.76/30 20.107.239.64/30 \
  20.118.139.208/30 20.141.10.196 52.235.253.128
end

for fragment in 'ip4:141.1' 'ip4:184' 'ip4:20' 'ip6:2a01:4f8:22'; do
  begin "defect 2: the fragment ${fragment} is a syntax error"
  record "v=spf1 ip4:45.67.89.4 ${fragment} -all"
  run example.com
  expect_rc 1
  expect_out
  expect_err "spf-grabber: error: example.com: syntax error in term '${fragment}'"
  end
done

begin 'defect 3: a and mx use the current domain inside an include'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.net -all"
example.com A 81.2.69.144
example.com MX 10 www.example.com.
_spf.example.net TXT "v=spf1 a mx -all"
_spf.example.net A 45.67.89.4
_spf.example.net MX 10 mail.example.net.
mail.example.net A 45.67.89.25
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4' '45.67.89.25'
expect_queries 0 'example.com. A'
expect_queries 0 'example.com. MX'
end

begin 'defect 3: a queries A and AAAA'
zone <<'EOF'
example.com TXT "v=spf1 a -all"
example.com A 45.67.89.4
example.com AAAA 2a0f:1234:5678::4
EOF
run example.com
expect_rc 0
expect_out '45.67.89.4' '2a0f:1234:5678::4'
end

begin 'defect 3: mx resolves every exchange to A and AAAA'
zone <<'EOF'
example.com TXT "v=spf1 mx -all"
example.com MX 10 mx1.example.com.
example.com MX 20 mx2.example.net.
mx1.example.com A 45.67.89.25
mx1.example.com AAAA 2a0f:1234:5678::25
mx2.example.net A 81.2.69.25
mx2.example.net AAAA 2a0f:4321::25
EOF
run example.com
expect_rc 0
expect_out '45.67.89.25' '81.2.69.25' '2a0f:1234:5678::25' '2a0f:4321::25'
end

begin 'defect 3: terms that contain the letter a are not an a mechanism'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.0/24 exp=explain.example.com ra=a:www.example.com -all"
example.com A 81.2.69.144
www.example.com A 81.2.69.145
EOF
run example.com
expect_rc 0
expect_out '45.67.89.0/24'
expect_query_count 1
end

for term in 'amx' 'aa' 'mxa:example.com' 'max' 'a-all'; do
  begin "defect 3: '${term}' is a syntax error, not an a or mx mechanism"
  record "v=spf1 ${term} -all"
  run example.com
  expect_rc 1
  expect_err "syntax error in term '${term}'"
  expect_query_count 1
  end
done

begin 'defect 4: only qualifier + or none adds networks'
record 'v=spf1 -ip4:45.67.89.1 ~ip4:45.67.89.2 ?ip4:45.67.89.3 +ip4:45.67.89.4 ip4:45.67.89.5 ~all'
run example.com
expect_rc 0
expect_out '45.67.89.4' '45.67.89.5'
expect_err_count 1 'the list may be broader than the policy'
expect_err "'?ip4:45.67.89.3' precedes '+ip4:45.67.89.4'"
end

begin 'defect 4: mechanisms that do not pass make no DNS query, apart from exists'
policy='v=spf1 -a:host.example.net ~mx:mail.example.net ?include:_spf.example.org -exists:x.example.org'
policy+=' -ptr ip4:45.67.89.4 -all'
record "${policy}"
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_queries 1 'x.example.org. A'
expect_query_count 2
end

begin 'defect 4: no broader-list warning when exclusions only follow'
record 'v=spf1 ip4:45.67.89.4 -ip4:45.67.89.5 ~a -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_no_err 'broader'
end

begin 'defect 4: an exclusion of the other address family does not warn'
record 'v=spf1 -ip6:2a0f:1234::/32 ip4:45.67.89.4 -all'
run example.com
expect_rc 0
expect_out '45.67.89.4'
expect_no_err 'broader'
: >"${FAKE_DIG_ZONE}"
record 'v=spf1 -ip4:45.67.89.5 ip6:2a0f:4321::/32 -all'
run example.com
expect_rc 0
expect_out '2a0f:4321::/32'
expect_no_err 'broader'
end

begin 'defect 4: an exclusion warns before a term of its address family'
record 'v=spf1 -ip6:2a0f:1234::1 ip4:45.67.89.4 ip6:2a0f:1234::/32 -all'
run example.com
expect_rc 0
expect_err "'-ip6:2a0f:1234::1' precedes 'ip6:2a0f:1234::/32': the list may be broader than the policy"
end

begin 'defect 4: an exclusion before a redirect warns'
zone <<'EOF'
example.com TXT "v=spf1 -ip4:45.67.89.5 redirect=_spf.example.net"
_spf.example.net TXT "v=spf1 ip4:45.67.89.0/24 -all"
EOF
run example.com
expect_rc 0
expect_out '45.67.89.0/24'
expect_err "'-ip4:45.67.89.5' precedes 'redirect=_spf.example.net'"
end

while IFS='|' read -r label line message; do
  begin "defect 5: ${label} is exit status 4 and writes nothing"
  zone <<<"${line}"
  printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
  run -o "${OUT_DIR}/list.txt" example.com
  expect_rc 4
  expect_out
  expect_err "${message}" 'nothing written'
  expect_file "${OUT_DIR}/list.txt" 'old'
  expect_files 'list.txt'
  end
done <<'EOF'
a timeout of the TXT query|example.com TXT !TIMEOUT|example.com TXT failed temporarily (no reply, dig exit status 9)
SERVFAIL|example.com TXT !SERVFAIL|DNS query for example.com TXT failed temporarily (SERVFAIL)
REFUSED|example.com TXT !REFUSED|(REFUSED)
another response code|example.com TXT !FORMERR|(FORMERR)
EOF

begin 'defect 5: a temporary failure deep in the recursion is exit status 4'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.net -all"
_spf.example.net TXT "v=spf1 a:mail.example.net -all"
mail.example.net A 45.67.89.25
mail.example.net AAAA !SERVFAIL
EOF
run example.com
expect_rc 4
expect_out
expect_err 'example.com > include:_spf.example.net: DNS query for mail.example.net AAAA failed temporarily (SERVFAIL)'
end

begin 'defect 5: a temporary failure is exit status 4 also with --keep-going'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 -all"
example.net TXT !TIMEOUT
EOF
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
run --keep-going -o "${OUT_DIR}/list.txt" example.com example.net
expect_rc 4
expect_file "${OUT_DIR}/list.txt" 'old'
expect_files 'list.txt'
end

begin 'defect 5: a dig failure without reply text is a temporary failure'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.4 -all"
EOF
cat >"${WORK}/bin/dig" <<'EOF'
#!/usr/bin/env bash
# Stand-in for dig: fails with exit status 10 and prints nothing.
set -u
exit 10
EOF
"${REAL_CHMOD}" 0755 -- "${WORK}/bin/dig"
SPF_GRABBER_DIG="${WORK}/bin/dig" run example.com
expect_rc 4
expect_err '(no reply, dig exit status 10)'
end

begin 'defect 6: an include loop is a permanent failure'
zone <<'EOF'
example.com TXT "v=spf1 include:a.example.net -all"
a.example.net TXT "v=spf1 include:b.example.net -all"
b.example.net TXT "v=spf1 include:A.EXAMPLE.NET. -all"
EOF
run example.com
expect_rc 1
expect_out
expect_err 'example.com > include:a.example.net > include:b.example.net > include:a.example.net: loop'
end

begin 'defect 6: an include of the domain itself is a loop'
record 'v=spf1 ip4:45.67.89.4 include:%{d} -all'
run example.com
expect_rc 1
expect_err 'example.com > include:example.com: loop'
end

begin 'defect 6: a redirect loop is a permanent failure'
zone <<'EOF'
example.com TXT "v=spf1 redirect=_spf.example.net"
_spf.example.net TXT "v=spf1 redirect=example.com"
EOF
run example.com
expect_rc 1
expect_err 'example.com > redirect=_spf.example.net > redirect=example.com: loop'
end

begin 'defect 6: the hard cap of 100 lookups fails even without --strict'
{
  printf 'example.com TXT "v=spf1 include:l1.example.net include:l1.example.net -all"\n'
  for level in 1 2 3 4 5; do
    printf 'l%d.example.net TXT "v=spf1 include:l%d.example.net include:l%d.example.net -all"\n' \
      "${level}" "$((level + 1))" "$((level + 1))"
  done
  printf 'l6.example.net TXT "v=spf1 ip4:45.67.89.4 -all"\n'
} | zone
run example.com
expect_rc 1
expect_out
expect_err 'more than 100 DNS lookups' 'more than 10 DNS lookups'
expect_queries 1 'l6.example.net. TXT'
end

begin 'defect 7: host bits are cleared'
record 'v=spf1 ip4:134.119.228.0/19 ip4:207.46.22.98/29 ip6:2a0f:1234:5678:9abc::1/48 -all'
run -v example.com
expect_rc 0
expect_out '134.119.224.0/19' '207.46.22.96/29' '2a0f:1234:5678::/48'
expect_err 'host bits cleared, 134.119.228.0/19 is 134.119.224.0/19' \
  'host bits cleared, 207.46.22.98/29 is 207.46.22.96/29' \
  'host bits cleared, 2a0f:1234:5678:9abc::1/48 is 2a0f:1234:5678::/48'
end

begin 'defect 7: several spellings of a network are one entry'
policy='v=spf1 ip4:45.67.89.0/24 ip4:45.67.89.77/24 ip6:2a0f:1234::/32 ip6:2A0F:1234:0:0::/32'
policy+=' ip6:2a0f:1234::1/32 ip6:2a0f:1234:0000::5 ip6:2a0f:1234::5/128 -all'
record "${policy}"
run example.com
expect_rc 0
expect_out '45.67.89.0/24' '2a0f:1234::/32' '2a0f:1234::5'
end

begin 'defect 5: an answer without recursion is exit status 4, also with --keep-going'
zone <<'EOF'
example.com TXT !RAW dig-txt-referral.out
example.net TXT "v=spf1 ip4:45.67.89.4 -all"
EOF
printf '%s\n' 'old' >"${OUT_DIR}/list.txt"
run -k -o "${OUT_DIR}/list.txt" example.net example.com
expect_rc 4
expect_err 'DNS query for example.com TXT failed temporarily (NOERROR without recursion)'
expect_file "${OUT_DIR}/list.txt" 'old'
end
