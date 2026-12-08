#!/bin/bash
set -e

cp /config/wg_confs/wg0.conf /etc/wireguard/wg0.conf
chmod 600 /etc/wireguard/wg0.conf

wg-quick up wg0

trap 'wg-quick down wg0; exit 0' SIGTERM SIGINT
tail -f /dev/null &
wait $!
