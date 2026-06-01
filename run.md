# 
HIST='[]'

# 
Q='Find Linux-compatible RNA-seq tools'
RESP=$(curl -sS -X POST http://127.0.0.1:8005/qvkg-app/invoke \
  -H "Content-Type: application/json" \
  -d "{\"input\":{\"input\":\"$Q\",\"chat_history\":$HIST}}")

A1=$(echo "$RESP" | jq -r '.output.output.content // .output.output // .response // "NO_ANSWER"')
echo "$A1"

# 
HIST=$(jq -cn --arg q "$Q" --arg a "$A1" '[[$q,$a]]')

# 
Q='Give me 3 options focused on bulk RNA-seq differential expression'
RESP=$(curl -sS -X POST http://127.0.0.1:8005/qvkg-app/invoke \


  -H "Content-Type: application/json" \
  -d "{\"input\":{\"input\":\"$Q\",\"chat_history\":$HIST}}")

A2=$(echo "$RESP" | jq -r '.output.output.content // .output.output // .response // "NO_ANSWER"')
echo "$A2"



Q='Design a robust bulk RNA-seq differential-expression workflow under Linux, free/open-source only, FASTQ input, output count matrix + DEG table, prefer R support.
Return ONLY:
1) 3-tool shortlist
2) 5-step pipeline
3) one-line HPC parallelization tip
Max 120 words total.
Cite tools as [tool_id] and use only evidence-backed tools.'

BODY=$(jq -cn --arg q "$Q" --argjson h "$HIST" '{input:{input:$q,chat_history:$h}}')
RESP=$(curl -sS -X POST http://127.0.0.1:8005/qvkg-app/invoke \
  -H "Content-Type: application/json" -d "$BODY")

ANS=$(echo "$RESP" | jq -r '.output.output.content // .output.output // .detail // "NO_ANSWER"')
echo "$ANS" | sed -n '1,12p'





