open terminal 1
srun -A chsi -p chsi-gpu --gres=gpu:1 -c 30 --mem=128G --pty bash -i


cd yourpath/ag/CAIRNS
source yourpath/apps/miniconda3/bin/activate ag


export TOOLDB_JSON_PATH=/path/to/tooldb.json
export KG_BACKEND=sqlite
export REUSE_PREPARED_DOCS=true
export REUSE_EMBEDDINGS=true
export REUSE_KG=true

bash run_cairns_once.sh



open terminal 2
curl -sS http://127.0.0.1:8005/docs >/dev/null && echo qvkg-up
module load Node.js/18.14.2
cd yourpath/ag/CAIRNS/webapp

rm -rf node_modules package-lock.json
npm install --legacy-peer-deps
npm run build

cat > build/config.json <<'EOF'
{"apiUrl":"http://127.0.0.1:8005/qvkg-app","appTitle":"CAIRNS Tool Explorer","subtitle":"Evidence-grounded chat for ToolDB-backed discovery"}
EOF
python3 -m http.server 3000 --directory build



open terminal 3

ssh -N \
  -L 3000:<compute-node>:3000 \
  -L 8005:<compute-node>:8005 \
  <your-netid>@<login-host>


ssh -N -J <your-netid>@<login-host> <your-netid>@<compute-node> \
  -L 3000:127.0.0.1:3000 \
  -L 8005:127.0.0.1:8005


use my own chrome:
http://127.0.0.1:3000