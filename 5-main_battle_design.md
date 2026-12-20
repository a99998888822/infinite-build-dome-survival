## 主战斗场景重构方案

注意：本文档只能人工手动修改，agent只读，禁止修改

- 重构的场景素材都放在：E:\project\godot-project\infinite-build-dome-survival\assets\sprites\battle_rework\processed 文件夹下
- 该文件夹对ai agent只读，禁止修改
- temp目录下表示是未经审阅的素材

### 场景设计

### 分辨率设计

- 场景地块：1920x1080下3x颗粒感，2560x1280下4x颗粒感
- 场景障碍物：
    - 石头类：
        - 石灯 stone_lantern_64 64x64 2x
        - 圆巨石 boulder_rounder 56×50 2x
        - 棱角石 chunk_angular 48×46 2x
        - 倒地圆石柱 column_drum_128 128x128 2x
        - 锁链石柱 exploration_pillar_128 128x128 2x
        - 锈剑石板 sword_slab_96 96x96 2x
        - 发光石柱 exploration_obelisk_192 192x192 2x
        - 发光石柱-暗 exploration_obelisk_192_dark 192x192 2x
        - 单片破石板 flat_moss_slab_lower 62x30 2x
    - 树木类：
        - 宽冠针叶树 conifer_broad 60×46
        - 高针叶树 conifer_tall 34×88
        - 幼针叶树 conifer_young 36×56
        - 枯树桩 stump_dead 34×36
    - 池塘类：
        - 小池塘1 pond_right 94x46 2x
- 场景地面装饰物：
    - 石头类：
        - 薄石板 slab_flat 68×28
        - 小石子簇 pebble_cluster 32×18
        - 碎砖散件 rubble_brick_scatter 40×20
    - 草类：
        - 三个聚合小蘑菇 giant_mushrooms_36 36x36 2x
        - 大片落叶 fern_mushroom_flowers 38x30 2x
        - 左倾大片落叶 fern_left 38x26 2x
        - 散落叶1 leaf_pile1 42x20 2x
        - 散落叶2 leaf_pile2 41x22 2x
        - 杂色蘑菇1 brown_mushroom1 36x22 2x
        - 杂色蘑菇2 brown_mushroom2 36x22 2x
- 角色：
    - 初心者：原图48分辨率，1080p下展示2x=96分辨率
    - 冰霜学徒：原图48分辨率，1080p下展示2x=96分辨率

### 场景设计

#### 收获小场景

##### 解锁法术
