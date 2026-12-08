# Peers' countries (the Peers page's World view)

Made by `tools/make_geo.py` (read its docstring for the download links). Nothing here is looked up online.

| File | From | Licence |
|---|---|---|
| `ip_country.bin` | [DB-IP](https://db-ip.com) IP to Country Lite, December 2026 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/): "IP geolocation by DB-IP", credited on the World view |
| `world.json` shapes and places | [Natural Earth](https://www.naturalearthdata.com) 1:50m admin 0 countries, simplified, Equal Earth projection | Public domain |
| `world.json` country names | [Unicode CLDR](https://cldr.unicode.org), through babel at build time | [Unicode License v3](https://www.unicode.org/license.txt) |
| `../qml/flags/*.png` (the flags next to peers) | [flag-icons](https://github.com/lipis/flag-icons) 7.6.0, rendered to 48×36 PNGs by `tools/make_flags.py` | MIT, `LICENSE.flag-icons.txt` beside them |

`ip_country.bin` (zlib): `P2PG1`, the number of countries, their two-letter codes, the IPv4 and IPv6 range counts,
then the IPv4 range starts (uint32, little-endian), a country index (byte, 0 = unknown) per range, the IPv6 range
starts (the top 64 bits, uint64) and their country indexes. `geo.country` finds the last start at or below the
address. Refresh it a few times a year: countries of addresses move slowly.
