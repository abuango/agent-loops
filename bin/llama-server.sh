#!/bin/bash
# llama-server.sh: serves the local model on port 8090, for two requests at a time
. "$HOME/loops/config.sh"
exec llama-server --port 8090 -m "$MODEL" \
  -ngl 99 -fa on \
  -c 393216 -np 2 --kv-unified-per-slot 196608 \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  --spec-type draft-mtp --spec-draft-n-max 3 \
  --jinja --chat-template-file "$CHAT_TEMPLATE"
