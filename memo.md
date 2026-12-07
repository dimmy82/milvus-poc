# Collection設計

## 各Keyの役割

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

## PrimaryKey、PartitionKey、ClusteringKeyに対してindexを作るべきか

### マルチテナント専用の切り札「Partition Key Isolation」がある

- たとえば企業向け SaaS で、1つの Collection に 「大企業A社（1,000万件）」 と 「中小企業B社（100件）」 のデータが同居しているとする
  - 通常の HNSW（Clustering Key のみ）の場合: 1つの Segment の中に他社のデータが混ざって 1つの HNSW グラフが作られます。すると B社の社員が tenant_id == "B" で検索したとき、路線図（HNSW）の 99.9% が A社のデータで塞がれているため、「道が途切れて検索精度（Recall）がガタ落ちする」「A社のノードばかり無駄に辿って遅くなる」 というベクトル検索特有の事故が起きます。
  - Partition Key ＋ "partitionKeyIsolation": true の場合: このオプションを ON にすると、Milvus は テナントごとに完全に独立した専用のミニ HNSW インデックス を裏側で自動生成してくれます。B社の検索時は「B社だけの 100件の HNSW」を直接見に行くため、大企業データの影響を一切受けず、精度も速度も 100% 保証されます。
- 「誰のデータか（==）」×「いつのデータか（>=）」の 2軸併用
  - Clustering Key は 1つの Collection に 1項目だけ しか設定できません。
そのため、「顧客（tenant_id）ごとにデータを分けつつ、さらにその顧客の中で直近2年（published_at）を速くしたい」という 2段階の絞り込み をやりたいときに、両方を組み合わせて使います。
    - 第1段階（Partition Key: tenant_id）→ まず対象顧客が入っている箱だけに絞る
    - 第2段階（Clustering Key: published_at）→ その箱の中で、直近2年の Segment だけを開く

| キーの種類 | 自動で作られる仕組み（目次レベル） | スカラーインデックスは自動で作られる？ | `indexParams` に追加すべき？ |
| --- | --- | :---: | --- |
| Primary Key<br>(`id`) | Bloom Filter ＋ PK管理マップ<br>（どのSegmentにそのPKがありそうか判定。これだけは常に物理RAM常駐） | 作られない | `entities/get` や `upsert` だけなら 不要。<br>（`filter` で `id like "news_%"` 等をやる場合のみ `INVERTED` や `TRIE` を追加） |
| Partition Key<br>(`tenant_id` 等) | ハッシュ振り分け機能のみ<br>（16個の箱のどれに入るかだけ決める） | 作られない | 【必須級】追加すべき（`INVERTED` 等）<br>1つの箱の中に複数テナントが同居するため、インデックスがないと箱の中をフルスキャンしてしまう（公式ドキュメントでも強く推奨）。 |
| Clustering Key<br>(`published_at` 等) | Segment ごとの最小〜最大値統計<br>（`PartitionStats`: 「Segment #9 は2025年1月〜8月」という目次のみ） | 作られない | 【推奨】追加した方がよい（`STL_SORT` 等）<br>完全に範囲外の古い Segment は目次だけでスキップできるが、「検索期間の境界をまたぐ Segment」や「入れた直後の未整理 Segment」の中を高速判定するために効く。 |

## PartitionKeyとClusteringKey併用



## いい感じなCollection設計のサンプル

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
        "fieldName": "text",
        "dataType": "VarChar",
        "elementTypeParams": {
          "max_length": 65535
        }
      },
      {
        "fieldName": "media",
        "dataType": "VarChar",
        "elementTypeParams": {
          "max_length": 32
        },
        "isPartitionKey": true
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
      "indexName": "vector_idx",
      "metricType": "IP",
      "indexType": "HNSW",
      "params": {
        "M": 16,
        "efConstruction": 200,
        "mmap.enabled": true
      }
    },
    {
      "fieldName": "media",
      "indexName": "media_idx",
      "indexType": "INVERTED"
    },
    {
      "fieldName": "published_at",
      "indexName": "published_at_idx",
      "indexType": "STL_SORT"
    },
  ],
  "params": {
    "partitionKeyIsolation": true,
    "mmap.enabled": true
  }
}

# HNSW のパラメータ
# - M: ノードあたりの最大リンク数
# - efConstruction: 構築時の探索幅
# - M: 16, efConstruction: 200 が精度とメモリ効率のバランスが最も良い定番の初期値です。

# mmap.enabledの設定
# - params.mmap.enabled
#   - false(default): 最初から各fieldは全部生データとして（indexを作ったやつはindexとして）メモリに乗っかっておく
#   - true: indexを作ってないやつはSSDに残したまま
# - indexParams.mmap.enabled
#   - false(default): 最初からindex全体をメモリに乗っかっておく
#   - true: ClusteringKeyによってよく検索に使われるSegmentが優先的にメモリに乗っかっておく、他のSegmentはもしメモリが足りなくなったら、SSDに残す。ClusteringKeyの検索内容によって入れ替わることがある
```

## 検索アルゴリズム比較

### 一押し: **HNSW + MMap + Clustering Key**

| インデックス種別 | 検索精度 (Recall) | 検索速度 (Latency) | メモリ消費量 (RAM) | インデックス構築速度 | 一言での特徴 |
| --- | :---: | :---: | :---: | :---: | --- |
| `FLAT`（総当たり） | 100%（完全一致） | 激遅（数百ms〜秒） | 中（1.0倍） | 最速（不要） | 数万件以下の小規模・正解比較用 |
| `HNSW` | ◎ 非常に高い (95〜99%+) | ◎ 最速 (数ms〜10ms台) | 大（約1.5倍前後） | 遅い | 迷ったらこれ。速度・精度ともに最強 |
| `HNSW_SQ` | ○〜◎ 高い (93〜98%) | ◎ 非常に速い | 小〜中（約0.4〜0.6倍） | やや遅い | HNSWの省メモリ版（バランス優秀） |
| `IVF_FLAT` | ○ 高い (90〜98%) | ○ 速い (10〜数十ms) | 中（約1.0倍） | 速い | 構築が速くチューニングが直感的 |
| `IVF_SQ8` | △〜○ 中〜高 (88〜95%) | ○ 速い | 小（約0.25〜0.3倍） | 速い | 手軽にメモリを1/4にしたい場合 |
| `IVF_PQ` | △ 低い (70〜85%程度) | ○ 速い | 極小（0.1倍以下） | 普通 | 精度を犠牲にしてでも極限まで圧縮 |
| `DISKANN` | ◎ 非常に高い (95〜99%) | △ 普通 (30〜100ms前後) | 小（約0.25倍） | 遅い | RAMに乗らない超大規模データの本命 |

## 注意: insertはPKの重複チェックはしないため、基本的に**upsert**を使う