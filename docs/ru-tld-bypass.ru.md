# Обход туннеля для `.ru` / `.su` / `.рф` (dnsmasq → nftables)

Имена в российских TLD идут напрямую через WAN, даже если их IP не входят в список RU CIDR (`amnezia_ru4`, его грузит `amnezia-ru-load`).

## Как это работает

1. **Список TLD.** `dns_ru_tlds` в `openwrt/lib/amnezia-dns-lib.sh` — единый встроенный список: `ru`, `su`, `xn--p1ai` (`.рф`). Он же питает RU DNS bypass (`dns_ru_bypass_domains`) и stanza nftset ниже.
2. **dnsmasq.** `openwrt/configure-dnsmasq-amnezia.sh` пишет в dhcp секцию `ipset` `dhcp.amnezia_ru_tld` (по одному `domain` на TLD, `name=amnezia_ru_tld4`, `table=fw4`, `table_family=inet`). Нужен `dnsmasq-full`; без него скрипт пишет заметку и выходит, остаётся только обход по CIDR.
3. **nft-множество.** `amnezia_ru_tld4` определено в `30-amnezia-classify.nft` и `30-amnezia-classify-direct.nft` как `type ipv4_addr; flags timeout; timeout 12h`. dnsmasq добавляет A-записи подходящих имён; запись истекает через 12 ч и добавляется снова при следующем ответе upstream DNS (повторное добавление таймер не обновляет).
4. **Классификатор.** В режиме `tunnel-default` `ip daddr @amnezia_ru_tld4 return` оставляет пакет без метки (WAN) — после `amnezia_direct4` и перед `amnezia_ru4`. В режиме `direct-default` множество не проверяется: непопавший трафик и так идёт напрямую.

## Зачем

- **CDN / anycast**: IP узла может быть вне RU CIDR, хотя имя оканчивается на российский TLD; путь через dnsmasq направляет разрешённый IP в WAN.
- **Истечение**: IP CDN переходят к зарубежным клиентам, поэтому записи устаревают, а не живут до перезагрузки.

## Ограничения

- **Первое обращение**: пока имя не разрешено через dnsmasq роутера, в множестве нет IP, и первое соединение может пойти через туннель. Клиенты должны использовать роутер как DNS.
- **Холодный кэш**: первый запрос имени должен завершиться, прежде чем в nft появится адрес.
- **Только IPv4**: в множестве лежат IPv4-адреса; чистые AAAA-потоки не матчатся.

## Обновление работающего роутера

Раньше `amnezia_ru_tld4` было interval-множеством. nft не умеет переопределять загруженное множество, поэтому `fw4 reload` падает с «File exists», пока старое не удалено. `amnezia-failover-ctl set-routing-mode` запускает `routing_swap_tld_set` (`openwrt/lib/amnezia-routing.sh`): он один раз заменяет множество вместе с полным набором правил одной транзакцией.

## См. также

- [amnezia_sites_ru_geoip.md](amnezia_sites_ru_geoip.md) — источник ipdeny `ru.zone`.
- [proposals/ru-tld-su-rf.md](proposals/ru-tld-su-rf.md) — реализованное предложение и находки на живом роутере.
