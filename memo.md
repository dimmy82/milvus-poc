# Collection設計

- PrimaryKey: Int64 または VarChar
  - 自動採番なら Auto ID を ON
- PartitionKey: ハッシュ分割
  - 適用されるfilter条件: **==, in [...]**
- ClusteringKey: ソート＆レンジ統計（Compaction時に近い値を同じSegmentに集め、各Segmentの最小値〜最大値を記録）
  - 適用されるfilter条件: **範囲検索（>, <, >=, <=）および ==**
  - MMap（または Tiered Storage）と合わせて設定すると、自動 Hot/Cold 化する
    - 効果:
      - 普段の検索の大半が「直近2年」であれば、直近2年の Segment だけが OS の物理 RAM キャッシュ上に常駐し続け、フルオンメモリとほぼ変わらない爆速で応答 します。
      - たまに「5年前のニュース」を検索したときだけ、SSD から昔の Segment をオンデマンドで読み込むため 「数十〜数百msほど遅いが、メモリをパンクさせずにちゃんと検索できる」 という理想的な挙動になります。
```Json
{
  "collectionName": "news",
  "schema": {
    "autoID": false,
    "enableDynamicField": false,
    "fields": [
      {
        "fieldName": "id",
        "dataType": "VarChar",
        "isPrimary": true,
        "elementTypeParams": {
          "max_length": 64
        }
      },
      {
        "fieldName": "vector",
        "dataType": "FloatVector",
        "elementTypeParams": {
          "dim": 768
        }
      },
      {
        "fieldName": "published_at",
        "dataType": "Int64",
        "isClusteringKey": true
      }
    ]
  },
  "indexParams": [
    {
      "fieldName": "vector",
      "metricType": "COSINE",
      "indexType": "AUTOINDEX"
    }
  ],
  "params": {
    "mmap.enabled": "true"
  }
}```