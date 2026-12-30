#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "$0")"
mkdir -p artifacts
scratch=$(mktemp -d)
export KUBECONFIG="$scratch/kubeconfig"
cluster="drain-lab-$$"
created=false

cleanup() {
  status=$?
  trap - EXIT
  if $created; then
    if (( status != 0 )); then
      kubectl get nodes,pods,pdb -o wide || true
      kubectl get events --sort-by=.lastTimestamp | tail -30 || true
      kubectl logs probe > artifacts/requests.jsonl || true
    fi
    kind delete cluster --name "$cluster" || status=1
  fi
  rm -f "$KUBECONFIG"
  rmdir "$scratch" || true
  exit "$status"
}
trap cleanup EXIT

kind create cluster --name "$cluster" --config cluster.yaml --wait 150s \
  --image kindest/node:v1.36.4@sha256:099e049362a1526b2db71494e1947aae99bd16290d7c895f2b7ea312e3cbfaed
created=true
kubectl wait --for=condition=Ready nodes --all --timeout=120s
kubectl create configmap probe --from-file=probe.py
kubectl apply -f workload.yaml
kubectl rollout status deployment/catalog --timeout=180s
kubectl wait --for=condition=Ready pod/probe --timeout=120s

phase() {
  kubectl exec probe -- sh -c 'echo "$1" >/tmp/next && mv /tmp/next /tmp/phase' sh "$1"
  kubectl get pods,pdb -o wide | tee "artifacts/$1.txt"
}

kubectl wait --for=jsonpath='{.status.currentHealthy}'=2 pdb/catalog --timeout=60s
kubectl wait --for=jsonpath='{.status.disruptionsAllowed}'=0 pdb/catalog --timeout=60s
kubectl exec probe -- python -c "import urllib.request; assert urllib.request.urlopen('http://catalog/', timeout=5).status == 200"
node=$(kubectl get pods -l app=catalog -o jsonpath='{.items[0].spec.nodeName}')
echo "Maintenance target: $node"

phase blocked
if kubectl drain "$node" --ignore-daemonsets --timeout=12s >artifacts/eviction.log 2>&1; then
  echo "Unexpected eviction with no disruption headroom" >&2
  exit 1
fi
cat artifacts/eviction.log
grep -qi 'disruption budget' artifacts/eviction.log
kubectl get node "$node" -o jsonpath='{.spec.unschedulable}' | grep -qx true

phase scale
kubectl scale deployment/catalog --replicas=3
kubectl rollout status deployment/catalog --timeout=180s
kubectl wait --for=jsonpath='{.status.disruptionsAllowed}'=1 pdb/catalog --timeout=60s

phase drain
kubectl drain "$node" --ignore-daemonsets --timeout=90s
kubectl wait --for=jsonpath='{.status.readyReplicas}'=2 deployment/catalog --timeout=60s
kubectl get pods -l app=catalog -o wide | tee artifacts/after-drain.txt
kubectl get pods -l app=catalog --field-selector=status.phase=Pending -o name | grep '^pod/'

phase restore
kubectl uncordon "$node"
kubectl rollout status deployment/catalog --timeout=120s
kubectl scale deployment/catalog --replicas=2
kubectl rollout status deployment/catalog --timeout=90s
kubectl wait --for=jsonpath='{.status.currentHealthy}'=2 pdb/catalog --timeout=60s
kubectl exec probe -- touch /tmp/stop
kubectl wait --for=jsonpath='{.status.phase}'=Succeeded pod/probe --timeout=40s
kubectl logs probe > artifacts/requests.jsonl
python3 report.py
