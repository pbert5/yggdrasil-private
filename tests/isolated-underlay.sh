#!/usr/bin/env bash
set -euo pipefail
if [[ ${1:-} != --inner ]]; then
  export PATH="$(readlink -f /run/current-system/sw)/bin:$PATH"
  exec unshare -Urnm "$0" --inner
fi
YGG=${YGG:?set YGG to yggdrasil package bin directory}
SOCAT=${SOCAT:?set SOCAT to socat binary}
dir=$(mktemp -d)
cleanup() { jobs -pr | xargs -r kill 2>/dev/null || true; rm -rf "$dir"; }
trap cleanup EXIT
mount -t tmpfs tmpfs /run
mkdir /run/netns
ip netns add ya
ip netns add yb
ip link add va type veth peer name vb
ip link set va netns ya
ip link set vb netns yb
ip -n ya link set lo up
ip -n yb link set lo up
ip -n ya addr add 10.222.0.1/30 dev va
ip -n yb addr add 10.222.0.2/30 dev vb
ip -n ya link set va up
ip -n yb link set vb up
for n in pa pb ia ib; do "$YGG/yggdrasil" -genconf -json > "$dir/$n.raw"; done
key() { jq -r '.PrivateKey[-64:]' "$dir/$1.raw"; }
# Start two public-underlay routers, connected solely across this veth.
for n in pa pb; do
  if [[ $n == pa ]]; then peers='[]'; listen='["tcp://10.222.0.1:19100"]'; else peers='["tcp://10.222.0.1:19100"]'; listen='[]'; fi
  jq --argjson peers "$peers" --argjson listen "$listen" --arg sock "unix://$dir/$n.sock" '.Peers=$peers | .Listen=$listen | .MulticastInterfaces=[] | .IfName="pub0" | .AdminListen=$sock' "$dir/$n.raw" > "$dir/$n.json"
done
ip netns exec ya "$YGG/yggdrasil" -useconffile "$dir/pa.json" > "$dir/pa.log" 2>&1 &
ip netns exec yb "$YGG/yggdrasil" -useconffile "$dir/pb.json" > "$dir/pb.log" 2>&1 &
for n in pa pb; do
  for i in {1..100}; do [[ -S $dir/$n.sock ]] && break; sleep .1; done
  [[ -S $dir/$n.sock ]] || { cat "$dir/$n.log"; exit 1; }
done
"$YGG/yggdrasilctl" -endpoint="unix://$dir/pa.sock" -json getSelf > "$dir/self.json"
address=$(jq -r '.address' "$dir/self.json")
jq --arg addr "tls://[$address]:19101" --arg allow "$(key ib)" --arg sock "unix://$dir/ia.sock" '.Listen=[$addr] | .Peers=[] | .AllowedPublicKeys=[$allow] | .MulticastInterfaces=[] | .IfName="none" | .AdminListen=$sock' "$dir/ia.raw" > "$dir/ia.json"
jq --arg peer "tls://[$address]:19101?key=$(key ia)" --arg sock "unix://$dir/direct.sock" '.Listen=[] | .Peers=[$peer] | .MulticastInterfaces=[] | .IfName="none" | .AdminListen=$sock' "$dir/ib.raw" > "$dir/direct.json"
jq --arg peer "tls://127.0.0.1:19102?key=$(key ia)" --arg sock "unix://$dir/ib.sock" '.Listen=[] | .Peers=[$peer] | .MulticastInterfaces=[] | .IfName="none" | .AdminListen=$sock' "$dir/ib.raw" > "$dir/ib.json"
ip netns exec ya "$YGG/yggdrasil" -useconffile "$dir/ia.json" > "$dir/ia.log" 2>&1 &
ip netns exec yb "$YGG/yggdrasil" -useconffile "$dir/direct.json" > "$dir/direct.log" 2>&1 &
direct_pid=$!
rejected=false
for i in {1..100}; do
  if [[ -S $dir/direct.sock ]] && "$YGG/yggdrasilctl" -endpoint="unix://$dir/direct.sock" -json getPeers > "$dir/direct-peers.json" 2>/dev/null && jq -e 'any(.peers[]; .last_error == "peer has no suitable addresses")' "$dir/direct-peers.json" >/dev/null; then
    rejected=true; break
  fi
  sleep .1
done
[[ $rejected == true ]] || { cat "$dir/direct.log" >&2; exit 1; }
kill "$direct_pid"
wait "$direct_pid" || true
ip netns exec yb "$SOCAT" TCP-LISTEN:19102,bind=127.0.0.1,fork "TCP6:[$address]:19101" > "$dir/proxy.log" 2>&1 &
ip netns exec yb "$YGG/yggdrasil" -useconffile "$dir/ib.json" > "$dir/ib.log" 2>&1 &
for i in {1..150}; do
  if [[ -S $dir/ib.sock ]] && "$YGG/yggdrasilctl" -endpoint="unix://$dir/ib.sock" -json getPeers > "$dir/peers.json" 2>/dev/null && jq -e --arg key "$(key ia)" 'any(.peers[]; .key == $key and .up)' "$dir/peers.json" >/dev/null; then
    echo "Direct 200::/7 peer rejected; pinned private session established through loopback relay over isolated Yggdrasil IPv6."
    exit 0
  fi
  sleep .2
done
cat "$dir/"*.log >&2
exit 1
