#! /bin/bash

time curl -X POST "http://localhost:19530/v2/vectordb/entities/search" -H "Content-Type: application/json" -d @search_query.json | jq .
