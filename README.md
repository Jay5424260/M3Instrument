# M3Instrument · 九号 M3 5寸仪表 iOS 端 HMI

把 DESIGN_SPEC 的仪表体验装进 iPhone：本机渲染完整仪表 UI，通过车辆「5 寸投屏模式」上屏到实车仪表，CarPlay 交互与 CarWithin 并存。车辆数据只读。

## 构建（需要 macOS + Xcode 15+）

方式一（XcodeGen，推荐）：

```bash
brew install xcodegen
cd M3Instrument
xcodegen            # 由 project.yml 生成 M3Instrument.xcodeproj
open M3Instrument.xcodeproj
```

方式二（手动）：Xcode → New Project → App（SwiftUI，iOS 16+）→ 把 `Sources/` 全部文件拖入，Bundle ID 自定。

## 真机安装（侧载）

- 免费 Apple ID：Xcode 直连 iPhone Run，7 天签名过期后重装。
- 长期侧载：AltStore / Sideloadly / 自签（按你现有习惯即可）。

## 上车（实车仪表显示）

1. 手机连车辆蓝牙并加入车辆热点（仪表默认 `192.168.1.1`，与官方投屏导航同一前置条件）。
2. 首次出画：先在「九号出行」开启"投屏导航"把仪表切入接收态；出画后可划掉官方 App
   （若本地 5012 被官方 App 占用会报端口占用，需先退出官方 App 再启动本 App 投屏）。
3. 本 App → 「投屏到仪表」：848×480 / 30fps / H.264 Baseline 1.5Mbps，UDP 5012（视频）+ 5013（心跳/bye）。
4. 5 寸路径无触控回传、无伴音（声音走手机/蓝牙）。
5. CarPlay 交互：与 CarWithin（开源）互斥占用同一投屏通道，切换时先停一方再启另一方。
   **本工程不实现、不克隆 CarPlay 协议**（CarWithin 的 CarPlay 会话依赖私有 API 与 MFi 身份，属其自身实现）。

> 协议规格来源：公开逆向资料（CarWithin, AGPL-3.0 项目文档）。本工程为线格式的独立重写，
> 未复制其代码，故不产生 AGPL 传染；线格式参数对 M3 5 寸的适用性需实车验证。

## 模块

| 目录 | 职责 |
|---|---|
| `Sources/Instrument/` | 仪表渲染：主题、弯道速度表、数据栏、动效 |
| `Sources/Data/` | `VehicleDataProvider`（只读）：`MockVehicleDataProvider` 调试；`NinebotCloudProvider`（经 ninecli 本地 REST 代理取云端只读数据）；`LiveRideProvider` BLE 占位 |
| `Sources/Projection/` | 投屏链路：`FrameSource`（SwiftUI→帧）、`VideoEncoder`（H.264）、`NinebotWire`（5012/5013 封包+心跳）、`NinebotUDPTransport`、`ClusterStreamOutput`（总装） |
| `Sources/App/` | 应用入口、调试台 |

## 车辆数据（只读）能力边界

| 字段 | 来源 | 状态 |
|---|---|---|
| 电量 / 续航 / 行程里程 / 电池温度 | 云端 `ninecli serve` 代理（`/vehicles/{sn}/status|travel|battery`） | ✅ 已实现 |
| 功率 `pwr` | 云端 | ⚠️ 字段存在，单位未证实 |
| 实时车速 / ODO / 胎压 F/R / 挡位 / 骑行模式 | 云端**无此字段**（轮询≥30s 也不适合骑行） | ❌ 需 BLE，公开协议缺失，`LiveRideProvider` 待实车抓包 |

- 云端接入方式：在电脑上跑 `ninecli login && ninecli serve`（PyPI 包），App 配置代理地址
  （模拟器 `127.0.0.1:18009`，真机填电脑局域网 IP）与车辆 SN。
- **绝不调用**车控端点（`engine_start/stop`、`bell`、`open_buck`）。
- 骑行 HUD 在 BLE 落地前由 Mock/本地推算驱动（调试台可见）。

## 安全约束

- 车辆数据层**只读**：不向整车总线写入任何信号，不伪造车速/ABS/TCS。
- 投屏/侧载属社区方案，改装影响自负；不做整车固件破解。
