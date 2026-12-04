#! /bin/bash

docker rm -f attu
docker rm -f milvus-standalone

docker run -d \
  --name milvus-standalone \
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
  --add-host=host.docker.internal:host-gateway \
  -p 127.0.0.1:8000:3000 \
  zilliz/attu:v3.0.0

docker network create milvus-nw
docker network connect milvus-nw milvus-standalone
docker network connect milvus-nw attu
