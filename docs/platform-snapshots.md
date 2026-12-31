# 平台目录与组件快照

## 新增来源

1. 在 `PlatformCatalog.published` 中登记唯一、稳定的 `GamePlatform` 标识、名称、图标、颜色标记和实际支持的能力。`steam`、`nintendo`、`playStation` 的值和顺序不得改变。目录在构造时拒绝重复项；合法但未登记的标识不会自动成为入口。
2. 提供 `AccountSource`，负责账号页、凭据状态、刷新、成功时间和可选的 `PlatformSnapshotRecord`；在宿主账号目录中登记适配器。已有平台的授权方式和本地账号文件保持各自独立。
3. 提供仅含展示字段的游戏记录：来源内 ID、标题、本地素材键、可选累计/两周分钟和最后游玩时间，以及适用的成就或奖杯。图片下载由宿主完成；共享记录不携带令牌、API 密钥、原始网络响应或远程图片地址。
4. 在隔离测试中创建单独的 `PlatformCatalog` 和虚构适配器，验证发现、同步、页面和筛选。不要把虚构来源加入正式目录或 Demo。

`FeaturedGame.identity` 与 `RecentGame.identity` 组合平台 ID 与来源内 ID，跨平台列表应使用它们作为标识；旧的来源内 `id` 和现有链接保持不变。`GameCountScope.library` 表示完整拥有库，`.played` 表示已玩记录，`.unknown` 表示来源未给出范围。累计和两周统计分别使用可选分钟；`nil` 为未知，`0` 为明确零。

## 消费与排序

`WidgetSnapshotStore.load()` 只读共享文件。对同一份 `WidgetSnapshots` 使用 `gameSnapshot(selecting:at:recentLimit:)` 先选择来源，再计算聚合和截取最近游玩列表；全选可用 `gameSnapshot(at:recentLimit:)`。`recentLimit` 只控制最近游玩列表；`recentHeroCandidates(at:limit:)` 控制近期英雄封面，默认维持原来的最多三项混排；显式数量在主队列不足时用日期来源补位。单独的 `backgroundHeroCandidates(at:)` 可在隐藏近期封面时继续提供背景。传入同一个时间可使预览与组件使用相同的日期边界。

`GameSnapshot.playtimeCoverage` 和 `periodCoverage` 的 `knownMinutes` 为 `nil` 时无可用合计，`isPartial` 表示仅部分记录已知；比例分母只能使用已知累计分钟，为零时不显示比例。`gameCountScopes` 和 `gameCountIsPartial` 用于提示数量范围。PSN 日期可进入近期列表，但累计时长不能计入两周分钟；平台专属成就、奖杯、等级和在线状态不相加。排序时不同平台的同一来源内 ID 仍为不同游戏。

## 共享文件、迁移和回退

- 既有 `accounts-widget.json` 保留三平台兼容投影。投影仅保留组件展示所需的数据；Steam 头像只保留构造原本地缓存键所需的文件名，不保留远程地址或 Steam ID。宿主的原本地记录和钥匙串键不变。
- `platforms-widget-v1.json` 存储带版本和发布标记的有序展示记录。先编码两份文件，先原子替换兼容投影，再原子替换版本文件。每项独立解码；未知版本、无效项或未登记来源不会破坏其他可读来源。
- 两份文件发布标记不一致时只使用兼容投影，避免把不同代的账号状态拼接。旧宿主重新写兼容文件会移除标记，新扩展因此优先读取旧宿主的当前三平台状态。兼容文件不可读时可从完整的已知版本展示记录恢复。
- 回退只停用新版读取路径并保留兼容文件、宿主本地记录和钥匙串；不要删除账号数据。兼容投影不要求迁移凭据，但真实设备的新旧宿主及 WidgetKit 交叉启动、无需重登和旧组件链接仍需实际验收。

运行 `bash scripts/check-platform-snapshots.sh` 可在临时目录验证虚构旧记录、覆盖统计、筛选、版本发布与回退；`bash scripts/check-hero-candidates.sh` 验证旧候选排序与链接。测试不读取或写入用户的 App Group 和真实账号。
