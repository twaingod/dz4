#!/usr/bin/env bash
set -eu

: "${CHECK_IP:?Укажи внешний IP машины check}"
: "${ALB_IP:?Укажи внешний IP балансировщика}"
config=$(mktemp)
trap 'rm -f "$config"' EXIT
cat > "$config" <<CONFIG
Host check
    HostName $CHECK_IP
Host first
    HostName 10.10.0.11
    ProxyJump check
Host second
    HostName 10.10.0.12
    ProxyJump check
Host *
    User student
    IdentityFile ~/.ssh/homework
    IdentitiesOnly yes
    ConnectTimeout 8
CONFIG

for vm in first second; do
    ssh -F "$config" "$vm" 'hostname; ip -brief address; systemctl is-active web && curl -fsS http://localhost:8080/'
done
for i in {1..12}; do
    curl -fsS --max-time 8 "http://$ALB_IP/"
done

restore() {
    ssh -F "$config" first 'sudo systemctl start web'
}
trap 'restore; rm -f "$config"' EXIT
ssh -F "$config" first 'sudo systemctl stop web && systemctl show web -p ActiveState'
sleep 26
for i in {1..10}; do
    reply=$(curl -fsS --max-time 8 "http://$ALB_IP/")
    echo "$reply"
    if [[ "$reply" != "Hello from second" ]]; then
        exit 1
    fi
done
restore
trap 'rm -f "$config"' EXIT
ssh -F "$config" first 'systemctl is-active web'
ssh -F "$config" check 'bash -s' <<'TEST'
hostname
for ip in 10.10.0.11 10.10.0.12; do
    echo "$ip"
    curl -sS --connect-timeout 4 --max-time 8 "http://$ip:8080/"
    code=$?
    echo "Exit code: $code"
    if [ "$code" != 28 ]; then
        exit 1
    fi
done
TEST
