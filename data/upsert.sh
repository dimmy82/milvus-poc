#! /bin/bash

curl -X POST "http://localhost:19530/v2/vectordb/entities/upsert" -H "Content-Type: application/json" -d @companies_1000.json
