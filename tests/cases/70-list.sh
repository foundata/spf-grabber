# Tests: deduplication, sorting, collapse, address families and domain input.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

begin 'sort: numeric by address, then by prefix length, IPv4 before IPv6'
policy='v=spf1 ip6:2c0f:f000::1 ip4:100.0.0.1 ip6:2a0f:5000::/48 ip4:9.9.9.9 ip4:80.1.2.0/24 ip6:2001:67c::/32'
policy+=' ip4:80.1.2.0/23 ip6:2a0f:5000::/32 ip6:2001:67c:0:1::/64 -all'
record "${policy}"
run example.com
expect_rc 0
expect_out '9.9.9.9' '80.1.2.0/23' '80.1.2.0/24' '100.0.0.1' '2001:67c::/32' '2001:67c:0:1::/64' \
  '2a0f:5000::/32' '2a0f:5000::/48' '2c0f:f000::1'
end

begin 'dedupe: networks listed by several domains appear once'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.0/24 ip6:2a0f:1234::/32 -all"
example.net TXT "v=spf1 ip4:45.67.89.1/24 ip6:2A0F:1234:0::/32 ip4:81.2.69.144 -all"
example.org TXT "v=spf1 ip4:81.2.69.144/32 -all"
EOF
run example.com example.net example.org
expect_rc 0
expect_out '45.67.89.0/24' '81.2.69.144' '2a0f:1234::/32'
end

begin 'collapse: covered networks of the same family are dropped'
policy='v=spf1 ip4:45.67.0.0/16 ip4:45.67.89.0/24 ip4:45.67.89.4 ip4:45.68.0.0/16 ip6:2a0f:1234::/32'
policy+=' ip6:2a0f:1234:5678::/48 ip6:2a0f:1235::1 -all'
record "${policy}"
run --collapse -v example.com
expect_rc 0
expect_out '45.67.0.0/16' '45.68.0.0/16' '2a0f:1234::/32' '2a0f:1235::1'
expect_err 'collapse: 45.67.89.0/24 is covered by 45.67.0.0/16'
run example.com
expect_out '45.67.0.0/16' '45.67.89.0/24' '45.67.89.4' '45.68.0.0/16' \
  '2a0f:1234::/32' '2a0f:1234:5678::/48' '2a0f:1235::1'
end

begin 'collapse: prefix lengths that are not a multiple of 4'
policy='v=spf1 ip4:45.64.0.0/10 ip4:45.127.255.255 ip4:45.128.0.1 ip6:2a0f:1230::/29'
policy+=' ip6:2a0f:1237:ffff::1 ip6:2a0f:1238::1 -all'
record "${policy}"
run --collapse example.com
expect_rc 0
expect_out '45.64.0.0/10' '45.128.0.1' '2a0f:1230::/29' '2a0f:1238::1'
end

begin '-4 prints IPv4 networks only'
simple_zone
run -4 example.com
expect_rc 0
expect_out '45.67.89.0/24'
run --ipv4-only example.com
expect_out '45.67.89.0/24'
end

begin '-6 prints IPv6 networks only'
simple_zone
run -6 example.com
expect_rc 0
expect_out '2a0f:1234:5678::/48'
run --ipv6-only example.com
expect_out '2a0f:1234:5678::/48'
end

begin '-4 evaluates the policies for IPv4 senders only'
zone <<'EOF'
example.com TXT "v=spf1 a:h1.example.net a:h2.example.net a:h3.example.net ip6:2a0f::/12 -all"
h1.example.net A 45.67.89.1
h2.example.net A 45.67.89.2
h3.example.net A 45.67.89.3
EOF
run -4 --strict example.com
expect_rc 0
expect_out '45.67.89.1' '45.67.89.2' '45.67.89.3'
expect_queries 0 'h1.example.net. AAAA'
expect_no_err 'void lookups' 'shorter than'
run --strict example.com
expect_rc 1
expect_err 'more than 2 void lookups for IPv6 senders'
end

begin '-6 evaluates the policies for IPv6 senders only'
zone <<'EOF'
example.com TXT "v=spf1 mx ip4:10.0.0.0/4 include:%{v}._spf.example.net -all"
example.com MX 10 mx.example.com.
mx.example.com AAAA 2a0f:1234::25
ip6._spf.example.net TXT "v=spf1 ip6:2a0f:4321::/32 -all"
EOF
run -6 example.com
expect_rc 0
expect_out '2a0f:1234::25' '2a0f:4321::/32'
expect_queries 0 'mx.example.com. A'
expect_queries 0 'in-addr._spf.example.net. TXT'
expect_no_err 'shorter than'
end

begin '--cidr prints a prefix length for single addresses'
record 'v=spf1 ip4:45.67.89.4 ip4:45.67.88.0/24 ip6:2a0f:1234::25 -all'
run --cidr example.com
expect_rc 0
expect_out '45.67.88.0/24' '45.67.89.4/32' '2a0f:1234::25/128'
end

begin '--min-entries counts the final list after the family filter'
record 'v=spf1 ip4:45.67.89.4 -all'
run -6 example.com
expect_rc 1
expect_out
expect_err 'the list has 0 entries, fewer than --min-entries 1; nothing written'
run --min-entries 2 example.com
expect_rc 1
run --min-entries 1 example.com
expect_rc 0
end

################################################################################
# Domains
################################################################################

begin '--domains-file: comments, blank lines, spaces, CRLF, case and duplicates'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.1 -all"
example.net TXT "v=spf1 ip4:45.67.89.2 -all"
example.org TXT "v=spf1 ip4:45.67.89.3 -all"
EOF
printf '# partner domains\n\nexample.com\n  EXAMPLE.NET.  # second\n\t\nexample.org\r\nexample.com\n# end' \
  >"${OUT_DIR}/domains"
run -f "${OUT_DIR}/domains" example.net
expect_rc 0
expect_out '45.67.89.1' '45.67.89.2' '45.67.89.3'
expect_query_count 3
end

begin '--domains-file: - reads standard input, files can be repeated'
zone <<'EOF'
example.com TXT "v=spf1 ip4:45.67.89.1 -all"
example.net TXT "v=spf1 ip4:45.67.89.2 -all"
example.org TXT "v=spf1 ip4:45.67.89.3 -all"
EOF
printf 'example.org\n' >"${OUT_DIR}/more"
run -f - --domains-file="${OUT_DIR}/more" <<<$'example.com\nexample.net'
expect_rc 0
expect_out '45.67.89.1' '45.67.89.2' '45.67.89.3'
end

begin '--domains-file: an invalid line is a usage error that names it'
printf 'example.com\nexa mple.com\n' >"${OUT_DIR}/domains"
run -f "${OUT_DIR}/domains"
expect_rc 2
expect_err "invalid domain 'exa mple.com'"
expect_query_count 0
end

begin '--domains-file: only comments and no arguments is a usage error'
printf '# nothing\n\n' >"${OUT_DIR}/domains"
run -f "${OUT_DIR}/domains"
expect_rc 2
expect_err 'no domain given'
end

if command -v python3 >/dev/null 2>&1; then
  begin '--domains-file: a file that cannot be opened is a usage error'
  record 'v=spf1 ip4:45.67.89.4 -all'
  python3 -I -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "${OUT_DIR}/domains"
  run -f "${OUT_DIR}/domains" example.com
  expect_rc 2
  expect_err "cannot read the domains file '${OUT_DIR}/domains'"
  expect_query_count 0
  end
fi
