# Tests: validation, normalization, non-global networks and minimum prefix lengths.
#
# Sourced by tests/run.sh, which provides the helper functions and the
# variables rc, out, err, ret, TOOL, WORK, OUT_DIR, REAL_CHMOD and FAKE_DIG_*.
#
# SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
# SPDX-License-Identifier: GPL-3.0-or-later

# shellcheck shell=bash
# shellcheck disable=SC2154 # the variables named above are set by tests/run.sh

while IFS='|' read -r input expected; do
  begin "IPv4 valid: ${input} is ${expected}"
  record "v=spf1 ip4:${input} -all"
  run --allow-non-global --min-prefix4 0 example.com
  expect_rc 0
  expect_out "${expected}"
  end
done <<'EOF'
0.0.0.0|0.0.0.0
1.2.3.4|1.2.3.4
255.255.255.255|255.255.255.255
10.20.30.40/32|10.20.30.40
100.64.0.0/10|100.64.0.0/10
0.0.0.0/0|0.0.0.0/0
9.8.7.6/8|9.0.0.0/8
192.168.1.255/31|192.168.1.254/31
EOF

for input in 256.0.0.1 1.2.3 1.2.3.4.5 01.2.3.4 1.2.3.04 1.2.3.00 1..3.4 .1.2.3 1.2.3.4. 1.2.3.-4 \
  1.2.3.a 0x1.2.3.4 1.2.3.4/33 1.2.3.4/033 1.2.3.4/-1 1.2.3.4/a 1.2.3.4/24/24 1.2.3.4:25 ::1 ''; do
  begin "IPv4 invalid: '${input}'"
  record "v=spf1 ip4:${input} -all"
  run --allow-non-global --min-prefix4 0 example.com
  expect_rc 1
  expect_err "syntax error in term 'ip4:${input}'"
  end
done

while IFS='|' read -r input expected; do
  begin "IPv6 valid and RFC 5952: ${input} is ${expected}"
  record "v=spf1 ip6:${input} -all"
  run --allow-non-global --min-prefix6 0 example.com
  expect_rc 0
  expect_out "${expected}"
  end
done <<'EOF'
2001:db8::1|2001:db8::1
2001:0DB8:0000:0000:0000:0000:0000:0001|2001:db8::1
::|::
::1|::1
1::|1::
0:0:0:0:0:0:0:0|::
2001:db8:0:0:1:0:0:1|2001:db8::1:0:0:1
2001:0:0:1:0:0:0:1|2001:0:0:1::1
1:0:0:0:2:0:0:0|1::2:0:0:0
2001:db8:0:1:1:1:1:1|2001:db8:0:1:1:1:1:1
1:2:3:4:5:6:7::|1:2:3:4:5:6:7:0
::2:3:4:5:6:7:8|0:2:3:4:5:6:7:8
0001:0002:0003:0004:0005:0006:0007:0008|1:2:3:4:5:6:7:8
::ffff:192.0.2.128|::ffff:c000:280
::1.2.3.4|::102:304
1:2:3:4:5:6:1.2.3.4|1:2:3:4:5:6:102:304
64:ff9b::192.0.2.33|64:ff9b::c000:221
FE80::ABCD:EF01|fe80::abcd:ef01
2001:db8:a:b:c:d:e:f/64|2001:db8:a:b::/64
2a01:4f8::/32|2a01:4f8::/32
::/0|::/0
2001:db8:0:0:0:0:0:1/128|2001:db8::1
2001:db8:8000::/33|2001:db8:8000::/33
2001:db8:ffff::/33|2001:db8:8000::/33
EOF

for input in 1:2:3:4:5:6:7:8:9 1:2:3:4:5:6:7 1::2::3 12345::1 :1:2:3:4:5:6:7 1:2:3:4:5:6:7: 1:::2 g::1 \
  1.2.3.4 ::1.2.3 ::1.2.3.4:5 1:2:3:4:5:6:7:1.2.3.4 ::256.1.1.1 ::01.2.3.4 1:2:3:4:5:6:7:8:: \
  ::1:2:3:4:5:6:7:8 2001:db8::/129 2001:db8::/064 2001:db8::/1/2 ':' '2001:db8::%eth0' '[2001:db8::1]' ''; do
  begin "IPv6 invalid: '${input}'"
  record "v=spf1 ip6:${input} -all"
  run --allow-non-global --min-prefix6 0 example.com
  expect_rc 1
  expect_err "syntax error in term 'ip6:${input}'"
  end
done

while IFS='|' read -r term expected; do
  begin "prefix length valid: ${term} is ${expected}"
  zone <<EOF
example.com TXT "v=spf1 ${term} -all"
example.com A 45.67.89.4
example.com AAAA 2a0f:1234:5678:9abc:def0:1234:5678:9abc
EOF
  run --allow-non-global --min-prefix4 0 --min-prefix6 0 example.com
  expect_rc 0
  read -r -a lines <<<"${expected}"
  expect_out "${lines[@]}"
  end
done <<'EOF'
ip4:45.67.89.4/0|0.0.0.0/0
ip4:45.67.89.4/1|0.0.0.0/1
ip4:45.67.89.4/8|45.0.0.0/8
ip4:45.67.89.4/9|45.0.0.0/9
ip4:45.67.89.4/24|45.67.89.0/24
ip4:45.67.89.4/31|45.67.89.4/31
ip4:45.67.89.4/32|45.67.89.4
ip6:2a0f:1234:5678:9abc:def0:1234:5678:9abc/0|::/0
ip6:2a0f:1234:5678:9abc:def0:1234:5678:9abc/1|::/1
ip6:2a0f:1234:5678:9abc:def0:1234:5678:9abc/16|2a0f::/16
ip6:2a0f:1234:5678:9abc:def0:1234:5678:9abc/17|2a0f::/17
ip6:2a0f:1234:5678:9abc:def0:1234:5678:9abc/63|2a0f:1234:5678:9abc::/63
ip6:2a0f:1234:5678:9abc:def0:1234:5678:9abc/127|2a0f:1234:5678:9abc:def0:1234:5678:9abc/127
ip6:2a0f:1234:5678:9abc:def0:1234:5678:9abc/128|2a0f:1234:5678:9abc:def0:1234:5678:9abc
a/0//0|0.0.0.0/0 ::/0
a/28//60|45.67.89.0/28 2a0f:1234:5678:9ab0::/60
a:example.com/32//128|45.67.89.4 2a0f:1234:5678:9abc:def0:1234:5678:9abc
EOF

for term in ip4:45.67.89.4/33 ip4:45.67.89.4/00 ip4:45.67.89.4/01 ip4:45.67.89.4/032 ip4:45.67.89.4/+1 \
  ip4:45.67.89.4/1a ip4:45.67.89.4/4294967328 ip6:2a0f::/129 ip6:2a0f::/00 ip6:2a0f::/0128 \
  ip6:2a0f::/1000000000000 a/33 a//129 a/00 a//01 a/-1 mx/3.2 'a/24/' 'a//64//64'; do
  begin "prefix length invalid: '${term}'"
  record "v=spf1 ${term} -all"
  run --allow-non-global --min-prefix4 0 --min-prefix6 0 example.com
  expect_rc 1
  expect_err "syntax error in term '${term}'"
  end
done

begin 'non-global: IPv4 networks inside or containing the ranges are dropped'
inside=(0.1.2.3 10.1.2.3 100.64.1.2 100.127.255.255 127.0.0.1 169.254.1.1 172.16.0.1 172.31.255.255
  192.0.0.8 192.0.2.1 192.168.0.1 198.18.0.1 198.19.255.255 198.51.100.1 203.0.113.1 224.0.0.1
  239.255.255.255 240.0.0.1 255.255.255.255 172.0.0.0/8 192.0.0.0/16 100.0.0.0/8 198.0.0.0/8)
record "v=spf1 ${inside[*]/#/ip4:} ip4:45.67.89.4 -all"
run example.com
expect_rc 0
expect_out '45.67.89.4'
for net in "${inside[@]}"; do expect_err "ip4:${net}: dropped "; done
expect_err 'dropped 172.0.0.0/8, it is not global unicast'
end

begin 'non-global: IPv4 neighbours of the ranges are kept'
kept=(1.0.0.1 9.255.255.255 11.0.0.0 100.63.255.255 100.128.0.0 126.255.255.255 128.0.0.0
  169.253.255.255 172.15.255.255 172.32.0.0 192.0.1.0 192.0.3.0 192.167.255.255 192.169.0.0
  198.17.255.255 198.20.0.0 198.51.99.255 198.51.101.0 203.0.112.255 203.0.114.0 223.255.255.255)
record "v=spf1 ${kept[*]/#/ip4:} -all"
run example.com
expect_rc 0
expect_out "${kept[@]}"
expect_no_err 'dropped'
end

begin 'non-global: IPv6 networks outside 2000::/3 or overlapping the documentation and benchmarking ranges'
inside=(::1 :: ::ffff:45.67.89.4 64:ff9b::1 100::1 fc00::1 fd12:3456::1 fe80::1 ff02::1 2001:db8::1
  2001:db8:ffff::/48 2001:d00::/24 4000::1 1fff:ffff::1 3fff::/20 3fff:0:1::1 3fff:fff:ffff::1
  3fff::/16 2001:2::/48 2001:2:0:1::1 2001::/30)
record "v=spf1 ${inside[*]/#/ip6:} ip6:2a0f:1234::1 -all"
run example.com
expect_rc 0
expect_out '2a0f:1234::1'
for net in "${inside[@]}"; do expect_err "ip6:${net}: dropped "; done
expect_err 'dropped 2001:d00::/24, it is not global unicast' 'dropped 3fff::/20, it is not global unicast' \
  'dropped 2001:2::/48, it is not global unicast'
end

begin 'non-global: IPv6 neighbours are kept'
neighbours=(2000::1 2001:db7:ffff:ffff::1 2001:db9::1 3fff:ffff:ffff:ffff:ffff:ffff:ffff:ffff 3fff:1000::1
  2001:1:ffff:ffff::1 2001:2:1::1)
record "v=spf1 ${neighbours[*]/#/ip6:} -all"
run example.com
expect_rc 0
expect_out '2000::1' '2001:1:ffff:ffff::1' '2001:2:1::1' '2001:db7:ffff:ffff::1' '2001:db9::1' '3fff:1000::1' \
  '3fff:ffff:ffff:ffff:ffff:ffff:ffff:ffff'
end

begin 'non-global: --allow-non-global keeps them'
record 'v=spf1 ip4:10.0.0.0/8 ip4:192.0.2.1 ip6:fe80::1 ip6:2001:db8::/32 -all'
run --allow-non-global example.com
expect_rc 0
expect_out '10.0.0.0/8' '192.0.2.1' '2001:db8::/32' 'fe80::1'
expect_no_err 'dropped'
end

begin 'non-global: addresses from a and mx are filtered too'
zone <<'EOF'
example.com TXT "v=spf1 a mx -all"
example.com A 192.168.1.1
example.com MX 10 mail.example.com.
mail.example.com A 45.67.89.25
mail.example.com AAAA fe80::25
EOF
run example.com
expect_rc 0
expect_out '45.67.89.25'
expect_err 'example.com: a (example.com A): dropped 192.168.1.1/32' 'mx (mail.example.com AAAA): dropped fe80::25/128'
end

begin 'min-prefix: an IPv4 network shorter than /8 fails the domain that published it'
zone <<'EOF'
example.com TXT "v=spf1 include:_spf.example.net -all"
_spf.example.net TXT "v=spf1 ip4:16.0.0.0/7 -all"
EOF
run example.com
expect_rc 1
expect_err 'example.com > include:_spf.example.net: ip4:16.0.0.0/7: 16.0.0.0/7 is shorter than the minimum /8'
run --min-prefix4 7 example.com
expect_rc 0
expect_out '16.0.0.0/7'
end

begin 'min-prefix: an IPv6 network shorter than /16 fails'
record 'v=spf1 ip6:2400::/15 -all'
run example.com
expect_rc 1
expect_err 'ip6:2400::/15: 2400::/15 is shorter than the minimum /16'
run --min-prefix6=15 example.com
expect_rc 0
expect_out '2400::/15'
end

begin 'min-prefix: ip4:0.0.0.0/0 fails like +all'
record 'v=spf1 ip4:0.0.0.0/0 -all'
run example.com
expect_rc 1
expect_err '0.0.0.0/0 is shorter than the minimum /8'
end

begin 'min-prefix: lengths given to a apply too'
zone <<'EOF'
example.com TXT "v=spf1 a/7 -all"
example.com A 45.67.89.4
EOF
run example.com
expect_rc 1
expect_err 'a/7 (example.com A): 44.0.0.0/7 is shorter than the minimum /8'
end

begin 'max-total: many /8 networks together fail like +all'
record "v=spf1 $(printf 'ip4:%d.0.0.0/8 ' 1 2 3 4 5 6 7 8 9 11 12 13 14 15 16 17)-all"
run example.com
expect_rc 1
expect_out
expect_err 'the IPv4 networks of the list cover more addresses than a /6 (--max-total4), reached at 5.0.0.0/8'
run --max-total4 4 example.com
expect_rc 0
end

begin 'max-total: covered networks count once, the limit itself is allowed'
record 'v=spf1 ip4:45.0.0.0/9 ip4:45.67.0.0/16 ip4:45.128.0.0/9 ip4:45.200.1.1 -all'
run --max-total4 8 example.com
expect_rc 0
expect_out '45.0.0.0/9' '45.67.0.0/16' '45.128.0.0/9' '45.200.1.1'
: >"${FAKE_DIG_ZONE}"
record 'v=spf1 ip4:45.0.0.0/9 ip4:45.128.0.0/9 ip4:46.0.0.1 -all'
run --max-total4 8 example.com
expect_rc 1
expect_err 'cover more addresses than a /8 (--max-total4), reached at 46.0.0.1/32'
end

begin 'max-total: the default follows a lower --min-prefix4'
record 'v=spf1 ip4:16.0.0.0/7 ip4:18.0.0.0/7 ip4:20.0.0.0/7 ip4:22.0.0.0/7 ip4:24.0.0.0/7 -all'
run --min-prefix4 7 example.com
expect_rc 1
expect_err 'more addresses than a /5 (--max-total4), reached at 24.0.0.0/7'
run --min-prefix4 0 example.com
expect_rc 0
end

begin 'max-total: IPv6 networks are limited too'
record "v=spf1 $(printf 'ip6:2a0%d::/16 ' 0 1 2 3 4)-all"
run example.com
expect_rc 1
expect_err 'the IPv6 networks of the list cover more addresses than a /14 (--max-total6), reached at 2a04::/16'
run --max-total6 13 example.com
expect_rc 0
end

# Non-ASCII input. spf-grabber works on bytes in the C locale, whatever locale
# its caller uses; dig prints the other bytes of a TXT record as \DDD.
begin 'non-ASCII bytes in a term are a syntax error'
record 'v=spf1 a:m\195\164il.example.com ip4:45.67.89.4 -all'
run example.com
expect_rc 1
expect_err "spf-grabber: error: example.com: syntax error in term 'a:m\\195\\164il.example.com'"
end

begin 'non-ASCII bytes in a macro are a syntax error'
record 'v=spf1 exists:%{d}.m\195\164.example.net ip4:45.67.89.5 -all'
run example.com
expect_rc 1
expect_err "syntax error in term 'exists:%{d}.m\\195\\164.example.net'"
end

begin 'bytes that are not UTF-8 are a syntax error'
record 'v=spf1 ip4:45.67.89.6 \255\254 -all'
run example.com
expect_rc 1
expect_err "syntax error in term '\\255\\254'"
end

begin 'a non-ASCII line in the domains file asks for the A-label form'
printf '%s\n' 'example.com' 'bücher.example' >"${WORK}/domains"
run -f "${WORK}/domains"
expect_rc 2
expect_err "invalid domain 'bücher.example'" 'A-label (xn--) form'
end

begin "the caller's locale does not change the result"
record 'v=spf1 ip6:2a0f:1234:5678::/48 ip4:81.2.69.0/24 ip4:45.67.89.0/24 -all'
LC_ALL='C.UTF-8' LANG='de_DE.UTF-8' LANGUAGE='de' run example.com
expect_rc 0
expect_out '45.67.89.0/24' '81.2.69.0/24' '2a0f:1234:5678::/48'
end
