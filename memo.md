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
      "metricType": "IP",
      "indexType": "HNSW",
      "params": {
        "M": 16,
        "efConstruction": 200
      }
    }
  ],
  "params": {
    "mmap.enabled": "true"
  }
}

# HNSW のパラメータ
# - M: ノードあたりの最大リンク数
# - efConstruction: 構築時の探索幅
# - M: 16, efConstruction: 200 が精度とメモリ効率のバランスが最も良い定番の初期値です。
```

- 検索アルゴリズム比較
  - 一押し: **HNSW + MMap + Clustering Key**

| インデックス種別 | 検索精度 (Recall) | 検索速度 (Latency) | メモリ消費量 (RAM) | インデックス構築速度 | 一言での特徴 |
| --- | :---: | :---: | :---: | :---: | --- |
| `FLAT`（総当たり） | 100%（完全一致） | 激遅（数百ms〜秒） | 中（1.0倍） | 最速（不要） | 数万件以下の小規模・正解比較用 |
| `HNSW` | ◎ 非常に高い (95〜99%+) | ◎ 最速 (数ms〜10ms台) | 大（約1.5倍前後） | 遅い | 迷ったらこれ。速度・精度ともに最強 |
| `HNSW_SQ` | ○〜◎ 高い (93〜98%) | ◎ 非常に速い | 小〜中（約0.4〜0.6倍） | やや遅い | HNSWの省メモリ版（バランス優秀） |
| `IVF_FLAT` | ○ 高い (90〜98%) | ○ 速い (10〜数十ms) | 中（約1.0倍） | 速い | 構築が速くチューニングが直感的 |
| `IVF_SQ8` | △〜○ 中〜高 (88〜95%) | ○ 速い | 小（約0.25〜0.3倍） | 速い | 手軽にメモリを1/4にしたい場合 |
| `IVF_PQ` | △ 低い (70〜85%程度) | ○ 速い | 極小（0.1倍以下） | 普通 | 精度を犠牲にしてでも極限まで圧縮 |
| `DISKANN` | ◎ 非常に高い (95〜99%) | △ 普通 (30〜100ms前後) | 小（約0.25倍） | 遅い | RAMに乗らない超大規模データの本命 |
