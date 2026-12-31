# Hourcade

macOS 桌面小组件，把 Steam、Nintendo Switch 和 PlayStation 的游玩数据汇成一张桌面大卡。宿主 App 负责连接账号、同步数据和管理缓存；所有卡片渲染由宿主与 WidgetKit 扩展共享同一套 Swift 6 / SwiftUI 代码。

## 功能

**桌面组件 · 10 款经典样式和 2 款独立配置组件**

- 在「桌面组件」中切换尺寸与样式，点「桌面试摆」打开可拖动的临时预览。鼠标移入可关闭，切换样式或离开页面也会结束试摆。
- 添加组件时，右键桌面空白处，选择「编辑小组件…」打开系统组件库，搜索 Hourcade。点击平台组件、A1 的近期封面或 A1 / M1 的平台栏可回到对应账号页。
- **在应用里设置经典款**。选择 A1、A2、A3 或 M1，点「组件设置」→「指定平台」，勾选后点「保存到 A1」（按钮随样式变化）。所有同编号的经典组件共享设置，已有组件无需重加。单平台经典款直接按编号选择游戏墙或排行。
- **让同款组件显示不同平台**。添加「自定义超大号组件」或「自定义中号组件」，右键点卡片，选「编辑“自定义超大号组件”…」或对应的中号编辑项。「编辑小组件…」只打开组件库。聚合模板可在「平台选择」改为「指定平台」后多选，游戏墙和排行可选一个平台。每张自定义卡单独保存。
- A1 可设近期封面数量、近 14 天统计和背景轮换。点「+N」可查看该组件统计范围内的全部平台。未知时长不计入合计，只有日期的游戏仍可出现在近期记录里。
- 调整时先预览，试摆或关闭弹窗都不会自动保存。应用内可加速查看轮换效果，保存后由 macOS 调度桌面刷新。

**数据接入**

- Steam：Web API（GetOwnedGames / GetRecentlyPlayedGames / GetSteamLevel / GetPlayerSummaries），Web API Key 存本机钥匙串
- Nintendo Switch：My Nintendo / Nintendo Store App 通道（OAuth + PKCE 浏览器登录），近 14 天时长来自官方每日记录
- PlayStation：PSN 浏览器登录（OAuth），累计时长 + 账号级奖杯；单游戏奖杯按行懒加载
- 启动即自动刷新所有已连接平台；任何一页都只读缓存，网络清扫在同步后后台执行

Nintendo 和 PlayStation 在「常规设置 → 浏览器登录」共用会话偏好，首次连接与重新登录一致。「跟随默认浏览器」可能复用已有登录状态；「隐私登录」请求独立会话。系统选择支持认证的浏览器，默认浏览器不支持时可能回退到 Safari，不能指定使用某个浏览器。登录状态能否复用取决于浏览器和平台。

**游戏素材**

- Steam 下载 1920 宽幅英雄图与 600×900 竖版封面；Nintendo 优先使用港服 eShop 官方 1920×1080 横幅（titleId 重定向 → 商品页 JSON-LD），缺失时回退游玩记录方图；PSN 使用 gamelist 自带图片
- 历史上的「游戏价值（参考价值）」价格功能已于 2026-10-03 整体移除，调查记录见 `docs/nintendo-eshop-banner-and-pricing.md`

## 系统要求

- macOS 15 或更高版本

## 离线演示

运行 `bash scripts/build-demo.sh`，再打开 `build/Hourcade Demo.app`。侧栏底部的「离线演示」可切换到首次连接，或恢复三平台示例。示例账号仅保存在内存中。演示包使用独立标识，不访问正式账号，不包含系统组件扩展，也不会启动后台同步、自动更新或匿名上报。

## 开发验证

运行 `bash scripts/check-hero-candidates.sh` 检查 A1 的混合平台优先级、PSN 近期日期排序、自动、隐藏和 1–5 款数量、日期边界和空状态，同时检查 Steam 资料链接、组件路由与最近游玩背景。检查直接编译共享快照模型，使用独立样例，不读取本机账号数据。

在已将 Sparkle 依赖解析到 `DerivedData/SourcePackages` 的开发环境中，运行 `bash scripts/check-account-directory.sh`。该脚本用离线示例、临时偏好和模拟发布器验证平台目录、失败隔离、重试及组件跳转。

运行 `bash scripts/check-widget-intents.sh` 检查真实 AppIntent 类型的两份独立配置与固定时刻的预览结果。该脚本不安装组件，系统桌面的保存与升级仍需单独实测。构建后运行 `bash scripts/verify-widget-bundle.sh /Applications/Hourcade.app`，检查宿主及扩展的配置元数据和二进制类型名称。

运行 `bash scripts/check-account-requests.sh` 和 `bash scripts/check-browser-authorization.sh` 检查错误分类、浏览器会话替身和回调。运行 `bash scripts/check-platform-snapshots.sh` 验证[平台快照兼容性](docs/platform-snapshots.md)，运行 `bash scripts/check-nintendo-artwork.sh` 检查素材解析和缓存。

## 隐私

Hourcade 默认每天最多上报一次匿名心跳（安装 UUID、App 版本、系统版本、芯片型号、语言），用于了解各版本的装机与留存情况，不含账号信息、游玩数据或任何可识别个人身份的内容。可在「常规设置 → 隐私」中随时关闭，关闭后立即停止上报。
