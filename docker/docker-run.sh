#! /bin/bash

docker rm -f attu
docker rm -f milvus-standalone
docker network create milvus-nw 2>/dev/null || true

docker run -d \
  --name milvus-standalone \
  --network milvus-nw \
  --security-opt seccomp:unconfined \
  -p 127.0.0.1:19530:19530 \
  -p 127.0.0.1:9091:9091 \
  -e DEPLOY_MODE=STANDALONE \
  -e ETCD_USE_EMBED=true \
  -e ETCD_DATA_DIR=/var/lib/milvus/etcd \
  -e COMMON_STORAGETYPE=local \
  -v $(pwd)/volumes:/var/lib/milvus \
  milvusdb/milvus:v3.0.6 \
  milvus run standalone

docker run -d \
  --name attu \
  --network milvus-nw \
  --add-host=host.docker.internal:host-gateway \
  -p 127.0.0.1:8000:3000 \
  -e MILVUS_URL=milvus-standalone:19530 \
  -e ATTU_SSRF_ALLOWLIST="milvus-standalone,172.16.0.0/12" \
  zilliz/attu:v3.0.0

# attuからmilvusを接続するとき、「milvus-standalone:19530」でアクセスできる