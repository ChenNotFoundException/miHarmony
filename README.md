# 鸿米（miharmony）

基于 HarmonyOS NEXT 原生 ArkTS / ArkUI 开发的小米家庭 / 米家（MIoT）控制应用。目标是在手机、平板、2in1 与穿戴设备上，通过小米云 / 米家 API 管理家庭、房间与设备，并尽可能打通局域网与 MQTT 通道。

> 当前版本：1.1.4-OS（bundleName `com.miha.harmony`）

> **鸿米（miharmony）** 基于开源项目 [鸿米家（miha）](https://github.com/MrCashmere/miha_hm) 1.1.4-OS，按米家风格设计稿改造了界面，许可证沿用 GPL v3。改动内容见下一节，来源与许可证的完整说明见文末的「来源与开源许可」一节。

## 鸿米的改动

在鸿米家 1.1.4-OS 的基础上做了以下改造：

- **主题**：新增「米家绿」主题色并设为默认；页面为中性浅灰底，卡片为不透明白卡、圆角 20vp、带柔和投影；深色模式为近黑底加深灰卡片。其它主题色预设保持原有观感。
- **首页设备卡**：图标在左上角，电源按钮在右上角，名称与状态在下方。设备开启时卡片按设备类型染一层淡色渐变（灯具暖光、空调冷色、净化清新绿、影音科技紫）；读到开关状态后显示「已开启 / 已关闭」。
- **首页全部开关**：「设备」标题右侧的拨动开关可一键开启或关闭当前列表里的全部可开关设备，只有部分设备开启时显示中间态。
- **长按隐藏卡片**：长按设备卡片，在菜单里选择「隐藏卡片」，该设备即从首页和信息页的列表里去掉，只影响本机，云端的家庭与设备不变。有被隐藏的设备时，「设备」标题下会显示「已隐藏 N 台，点击恢复」，点开可以逐台恢复或全部恢复。
- **设备详情页**：主电源改为居中的大圆开关；2 到 4 个选项的模式、挡位改用分段开关。
- **应用图标**：更换为新设计的「房屋 + 字母 m」图标，使用鸿蒙的分层图标格式。
- **首页布局**：首页只保留搜索、房间筛选和设备列表，顶部留白按标题栏的实际高度计算，内容紧接在家庭名称下方。
- **桌面卡片**：提供五种服务卡片，可以在桌面上直接开关设备、查看室内环境。应用在前台读到的设备状态会立即同步到卡片，用法见下面的「桌面卡片」一节。
- **外观**：默认开启沉浸光感，卡片、房间筛选和弹出的面板都使用光感材质，开启状态的设备卡片在材质之上叠一层半透明的类型染色，页面底色是带有一点色彩变化的淡渐变。在「设置」页的第一项或「外观设置」里关闭「沉浸光感」后，界面变为扁平的白色卡片加中性浅灰页面底色（两处是同一个开关）。
- **默认设置**：首页双列、沉浸光感开启。首页双列只对尚未保存过设置的安装生效；沉浸光感会在更新后自动开启一次，之后在外观设置里的选择会被保留。

### 桌面卡片

应用提供五种桌面卡片（服务卡片），都沿用应用首页的配色，并支持深色模式：

| 卡片 | 规格 | 内容 |
| --- | --- | --- |
| 快捷开关 | 1×2 | 一台设备的名称、状态和开关 |
| 设备开关 | 2×2 | 一台设备的图标、名称、状态和电源按钮 |
| 全部设备 | 2×4 | 全部开关，加 4 台常用设备 |
| 设备网格 | 4×4 | 全部开关，加最多 11 台设备 |
| 室内环境 | 2×2 | 温度、湿度和空气质量 |

点按规则：

- **显示一台设备的卡片**（快捷开关、设备开关）：点按开关或电源按钮切换设备；点按卡片的其余区域不会切换开关，而是进入应用里这台设备的详情页。
- **显示多台设备的卡片**（全部设备、设备网格）：点一台设备的图标切换这台设备；点右上角的全部开关，只要不是全部开启就全部开启，已经全部开启时则全部关闭；点标题区域进入应用，勾选这张卡片要显示的设备。每一张这样的卡片单独保存自己的选择：全部设备卡最多 4 台，设备网格卡最多 11 台，顺序沿用首页；一台也不选时，显示首页顺序里的前几台。
- **室内环境**：点按卡片进入应用的「信息」页。空气质量按 PM2.5 分为优、良、差三档。

常用设备清单与应用首页的设备顺序一致，只包含可以开关的设备。

添加卡片有两种方式：

- **从应用里添加**：在「我的」标签页点「桌面卡片」，选择一种卡片。显示一台设备的卡片需要再选一台设备。然后在弹出的系统页面里点「添加到桌面」。在首页长按一台设备并选择「添加桌面卡片」，可以直接为这台设备添加快捷开关卡。
- **从桌面上添加**：长按桌面上的应用图标，选择「服务卡片」来添加。如果这时显示一台设备的卡片还没有选定设备，它会显示「点此选择要控制的设备」；点按后应用会直接弹出设备选择面板，选一台设备即可。

目前显示一台设备的卡片要更换设备时，需要移除卡片后重新添加。

卡片上显示的内容在下面这些时候更新：

- **应用在前台时**：首页每读完一轮设备的开关状态（打开应用、回到首页、下拉刷新），以及在应用里每切换一次设备开关，都会立即把最新的状态发给所有显示设备的卡片，卡片不必再自己联网。应用读到环境数据时（启动时，以及打开「信息」页期间），环境卡也会立即更新。
- **点按卡片时**：点按后立即重新读取设备的状态。切换开关之后还会再回读几次来确认结果，因为有的设备要在切换后一两秒才报告新状态。
- **之后的 30 分钟内**：点按过卡片、从桌面添加了卡片，或应用刚退到后台之后，卡片每 5 分钟自动刷新一次。5 分钟是系统允许的最短间隔，系统还限制每张卡片每天的定时刷新次数，所以每张卡片每天最多安排 24 次这样的刷新，其余次数留给每 30 分钟一次的常规刷新。
- **其余时间**：由系统每 30 分钟刷新一次。应用发布的环境数据超过一分钟没有更新时，环境卡在每次刷新时会自己读取传感器，更新温度、湿度和空气质量。

应用没有运行时，卡片只能依靠系统的定时刷新；系统没有向第三方应用开放「卡片重新显示时刷新」。以上刷新方式已在 HarmonyOS 7.0 的真机上验证了应用发布状态后卡片随之更新、在卡片上点按切换设备；5 分钟一次的快速刷新已确认申请成功，系统到时是否刷新还没有实际观察过。

界面原型、桌面卡片设计、应用图标及其源文件放在 `design/` 目录，说明见 [design/README.md](design/README.md)。

### 已知问题

- **家庭消息页面没有数据**：页面目前显示「暂无家庭消息」，尚不能确定是账号里确实没有消息，还是请求条件不对。排查过程和下一步的方向见 [docs/家庭消息排查记录.md](docs/家庭消息排查记录.md)。

### 构建

- 需要支持 API 26 的 DevEco Studio。
- 如果本机 SDK 版本号与 `build-profile.example.json5` 里的 `compileSdkVersion` 不一致（例如工程写的是 26.0.0，本机是 26.0.1），复制模板为 `build-profile.json5` 后删掉 `compileSdkVersion` 和 `targetSdkVersion` 两行，即可使用 DevEco Studio 自带的 SDK。
- `build-profile.json5` 不入库，请按「构建」一节自行生成签名配置。

### 验证状态

以上界面改动已通过 hvigor 编译和仓库自带的静态检查，并已在 HarmonyOS 7.0 的真机上安装运行。各项界面效果由使用者在真机上查看确认，目前仍在根据反馈调整。

## 更新日志

| 版本 | 主要内容 |
| --- | --- |
| **1.1.4-OS** | 修好长期失效的「双列模式」：首页设备卡改两列网格（图标在左上角、快捷开关在右下角），骨架屏跟随列数；设备页双列拆成独立开关并默认关闭（标注「不实用」）；登录页右上角新增「跳过登录」与「外观设置」两个圆钮，跳过登录后按「未登录用户」显示并提供「登录」入口；首页顶栏新增「切换家庭」按钮并适配沉浸光感；选择家庭页卡片改用沉浸光感材质、去掉成排卡片的多余投影 —— [完整说明](docs/1.1.4.md) |
| [1.1.3-OS](docs/1.1.3.md) | 新增「主题色流光」与「卡片流光触感」开关，按压卡片的流光改用主题色并可跟手；新增「涟漪粉」「流萤绿」两个浅色主题色，主题色底上的字色按深浅自动取黑 / 白；修复切换标签页后列表不回顶部、更换主题色后底栏高亮不跟随、耗材中心文字看不清 —— [完整说明](docs/1.1.3.md) |
| [1.1.2-OS](docs/1.1.2.md) | 新增「卡片沾色」与「高权限自定义主题色」开关；深色模式改为跟随系统 / 浅色 / 深色三选一；修复卡片按压变色、沾色后卡片变大、小按钮背后阴影 —— [完整说明](docs/1.1.2.md) |
| [1.1.1-OS](docs/1.1.1.md) | 修复部分设备启动闪退、超大照片背景裁切不出图、折叠屏裁剪框比例、主题色与页面底色不同步等问题；卡片在沉浸光感不可用时降级为毛玻璃 —— [完整说明](docs/1.1.1.md) |
| [1.1.0-OS](docs/1.1.0.md) | 新增全局主题色、耗材中心、本地智能（场景）、设备管理、家庭消息；沉浸光感覆盖卡片 / 按钮 / 弹窗；修复登录、云端接口与局域网的多处问题 |
| 1.0.7-OS | 首个开源版本 |

每个版本的完整说明放在 `docs/<版本号>.md`，发版时在这里补一行即可。



## 功能特性

- **米家扫码登录**：基于 `serviceLogin` 的二维码登录流程，长期轮询票据，自动组装授权数据；登录页可跳过登录，以未登录状态浏览界面与调整外观。
- **家庭 / 房间 / 设备管理**：拉取家庭列表、房间与设备数据，支持设备在线 / 缓存 / 离线状态区分；首页顶栏可切换当前家庭或「全部家庭」。
- **动态设备控制**：按 MIoT-Spec V2 实例解析设备能力，动态生成属性与动作控件，无需为每个设备型号写死 UI；支持带参数的 action 输入。
- **设备能力翻译**：服务类型与设备能力显示名翻译，覆盖常见米家设备类型。
- **局域网发现**：基于 mDNS 发现 `_miot-central._tcp.local.` 的 MIPS 服务。
- **LAN 传输层**：`LanCrypto`（AES-CBC / MD5 / PKCS7 / 报文分帧）+ UDP Socket + `LanDeviceTransport`，为局域网直连控制做准备。
- **MQTT 抽象**：状态机、订阅管理，保留私有服务器 / 证书参数接入位。
- **通知与后台能力**：通过 `DeviceEventBus` 驱动原生通知；仅声明系统允许的后台通知能力。
- **外观设置**：自定义背景（含裁切）与字体管理，全局沉浸光感开关、主题色流光与卡片流光触感开关。
- **备份与恢复**：导出为 ZIP 压缩包，可选附带自定义背景与字体，恢复时同步还原资源，并按设备比对过滤不适用设置项。
- **反馈与日志**：完整日志模式，导出日志时对 Token、密钥等敏感参数脱敏；支持教程与选择保存位置。
- **悬浮底栏与主页优化**：主页平滑切换、隐藏离线设备实时生效、首页设备卡双列（两列网格，图标左上 / 快捷开关右下）、音箱播放 / 麦克风控制与音量阶梯调节。
- **本地智能（场景）**：`LocalSceneStore` 保存仅在本机执行的场景与定时（不同步米家云端），`SceneCreatePage` 编辑。
- **耗材与消息**：`MijiaApiClient` 拉取耗材余量与家庭消息，`ConsumablesPage` 汇总展示。
- **设备整理**：`DeviceOverrideStore`（改名 / 换房 / 置顶）、`DeviceRemovalStore`（本地移除记录），`DeviceManagePage` 管理。

## 页面一览

| 页面 | 说明 |
| --- | --- |
| LoginPage | 米家二维码登录 |
| FamilySelectPage | 家庭选择（首页顶栏「切换家庭」入口，可切到某个家庭或「全部家庭」） |
| HomePage / RoomsPage | 家庭概览与房间设备列表 |
| DeviceDetailPage | 设备详情，按 MIoT-Spec 动态渲染属性 / 动作控件 |
| DeviceManagePage | 设备管理（移除记录 / 批量整理） |
| ScenePage | 智能：本地智能列表、云端自动化 / 手动场景执行 |
| SceneCreatePage | 本地智能（场景）创建与定时编辑 |
| ConsumablesPage | 耗材余量总览 |
| SettingsPage | 设置入口 |
| AppearanceSettingsPage / BackgroundCropPage / FontManagePage | 外观、背景裁切、字体管理 |
| BackupRestorePage | 备份导出 / 恢复 |
| FeedbackPage | 反馈与日志导出 |
| AboutPage / AboutDevicePage | 关于应用与设备信息 |

## 项目结构

```text
.
├── AppScope/                 # 应用级配置（bundleName、图标、版本）
├── entry/                    # entry 模块
│   └── src/main/ets/
│       ├── entryability/     # EntryAbility、深链（xiaomihome://oauth）
│       ├── pages/            # 页面
│       ├── components/       # 可复用组件
│       ├── models/           # 家庭 / 房间 / 设备 / MIoT-Spec 模型
│       ├── repositories/     # 数据仓库与缓存
│       ├── services/         # OAuth、数据、通知、备份恢复、反馈日志
│       ├── cloud/            # XiaomiCloudClient、MijiaApiClient、Spec 解析
│       ├── oauth/            # OAuth / 米家扫码登录
│       ├── lan/              # mDNS 发现、UDP、LAN 加密与传输
│       ├── mqtt/             # MQTT 客户端抽象
│       ├── network/          # HTTP 客户端
│       ├── storage/          # 安全存储与本地缓存
│       ├── events/           # DeviceEventBus
│       ├── controllers/      # DeviceController 等控制层
│       ├── utils/            # 工具函数
│       └── generated/        # 生成代码
├── build-profile.json5       # SDK 版本、产品配置（签名需自行配置）
├── hvigor/                   # hvigor 构建配置
├── oh-package.json5          # 工程依赖
├── .gitignore
├── LICENSE                   # GPL v3
└── README.md
```

## 技术要点

- **框架**：HarmonyOS NEXT，ArkTS + ArkUI 声明式开发。
- **SDK**：compileSdkVersion / targetSdkVersion 26.0.0，compatibleSdkVersion 6.1.1(24)。
- **设备形态**：phone、tablet、2in1、wearable。
- **数据流**：`Repository / Service` → `DeviceController` → 多 Transport（Cloud / LAN / MQTT）→ `DeviceEventBus` 分发属性变化、上下线、动作结果与错误。
- **能力渲染**：`CapabilityRenderer` 将 MIoT-Spec 描述转换为控件描述，避免硬编码设备型号。
- **缓存**：`JsonCache` 等本地缓存区分 online / cached / stale 状态。
- **沉浸光感材质**：见下节「沉浸光感（API 26）」。
- **安全**：Token 等敏感信息使用系统安全存储；日志导出对敏感参数脱敏。

## 沉浸光感（API 26）

HarmonyOS API 26 引入 `uiMaterial`（系统材质）与 `systemMaterial()`，应用可把「沉浸光感」材质挂在组件上。本项目的实现要点：

- `utils/SystemMaterial.ets`：材质构造、系统开关判定与降级逻辑。
- `components/MaterialCard.ets`：卡片统一容器，内部叠一层**透明 Toggle** 承载材质。

### 失效的两个真实原因

**1）应用级状态没配（主因）。** `uiMaterial.getMaterialInfo().state` 读的不是用户设置，而是 entry 模块
`module.json5` 里的 metadata：

| 配置值 | 枚举值 | 表现 |
| --- | --- | --- |
| `default` | `MaterialState.DEFAULT` | 系统按默认规则处理部分组件，普通组件可主动设置材质 |
| `enable` | `MaterialState.ENABLE` | 更多系统组件自动使用材质，普通组件仍可主动设置 |
| `disable` | `MaterialState.DISABLE` | 关闭整个应用的沉浸材质，**主动设置的材质也一并失效** |

本工程此前**完全没有配置这一项**，一旦解析为 `disable`，材质就永远不会渲染，且这是代码绕不过的——
必须改 `module.json5` 并**重新构建安装**（该值打进安装包，页面上的开关改不了它）。
现已显式配置为 `enable`。

**2）生效范围与组件类型约束。** 官方《组件适配沉浸光感》规定：

- **按钮与选择类组件**（`Button` / `Select` / `Toggle` / `Slider` / `ChipGroup` / `SegmentButton`）
  **可在页面内全部区域生效**；
- **其余组件**（布局容器、滚动容器等）的通用属性 `systemMaterial`
  **只在 Navigation / NavDestination 标题栏，或 `barPosition` 为 `BarPosition.End` 的底部 TabBar 中生效**，
  在其他区域设置无效。

卡片位于 NavDestination 内容区，所以把 `systemMaterial` 直接挂在 `Column` / `Row` 上必然无效。

### 各 ToggleType 的差异（决定承载方式的关键）

| ToggleType | 官方行为 |
| --- | --- |
| `Checkbox` | **当前未适配沉浸光感效果，设置后无效果**（中间那个圈是 Checkbox 自己的图形，不是材质） |
| `Switch` | 材质参数**仅作为开启标记**，实际使用组件内部预设视觉参数，只影响滑块大小/样式/阴影——永远只覆盖开关本体那片区域 |
| `Button` | 效果与 `Button` 组件相同，影响背景色、边框、阴影 |

因此：

- **卡片**（需要覆盖整块矩形）→ `MaterialCard` 用 `ToggleType.Button` 作承载层；
- **圆形按钮** → `IconCircleButton` **同样用 `ToggleType.Button` 作承载层**，图标用 `SymbolGlyph`
  叠在上面。官方虽然写了 `Button` 支持 `systemMaterial`，但**真机实测普通 `Button` 挂材质不渲染**，
  所以全仓统一只走 Toggle，不直接给 `Button` 挂材质。

材质生效时其样式优先级**高于组件原有的背景色、模糊、阴影与边框**，所以承载层/按钮要让出自身底色。

承载层尺寸用 `LayoutPolicy.matchParent` 而不是 `height('100%')`：卡片高度由内容撑开，
父容器 `Stack` 自身没有确定高度，百分比高度在「先撑开容器、再适配子组件」的场景里语义不明确，
`matchParent` 才能保证承载层与卡片等大（见 `LayoutPolicy` 文档中 wrapContent 容器与 matchParent 子组件的规则）。

### 历史上的自锁（已移除）

旧实现把 `getMaterialInfo().state === DISABLE` 当成「本应用不能渲染」，直接 `return uiMaterial.Material.empty`，
又拿同一个状态作为降级条件——等于应用自己把光感关掉。现在 `MaterialState` **只用于诊断展示**，
材质只要构造成功就下发，画不画由系统按生效范围决定；材质改为惰性构造，构造失败返回 `null`
（绝不返回 `Material.empty`，那等于「显式不画」，会把失败伪装成静默失效）并降级为毛玻璃。

> 注意：`enable` 会让系统组件（Select / Toggle / Slider / 菜单 / 弹窗）自动使用沉浸材质，
> 且材质样式优先级高于组件原有背景色、模糊、阴影与边框。若发现这些组件观感异常，
> 可把 `module.json5` 的值改回 `default`（仍允许主动设置材质），重新构建即可。

### 排查工具

「外观设置 → 全局沉浸光感」下方会显示一行诊断（`materialDiagnostics()`），形如
`API=26 材质=已构造 状态=非DISABLE 开关=开 承载=下发材质`。

- `材质=构造失败`、`状态=DISABLE`、或 `API` 小于 26 → 回到上面第 1 条查 `module.json5` / `ImmersiveMaterial` 构造；
- 全部正常但界面无光感 → 检查承载组件的类型是否符合上表（`Checkbox` 必然无效）。

### 卡片迁移约定（MaterialCard 参数）

ArkTS 不允许在「尾随闭包初始化的自定义组件」后面继续链式调用属性——
`MaterialCard({...}) { ... }.onClick(...)` 会直接报 `Cannot find name 'onClick'`。
因此旧卡片容器 `Row` / `Column` 上的属性必须改写成 `MaterialCard` 的构造参数：

| 旧写法 | 现写法 |
| --- | --- |
| `Row({ space: 12 })` / `Column({ space: 6 })` | `cardDirection` + `cardSpace` |
| `.padding(...)` / `.borderRadius(...)` / `.backgroundColor(...)` | `cardPadding` / `cardRadius` / `cardBackground` |
| `.hoverEffect(...)` / `.focusable(...)` / `.enabled(...)` / `.opacity(...)` | `cardHoverEffect` / `cardFocusable` / `cardEnabled` / `cardOpacity` |
| `.onClick(...)` / `.bindMenu(...)` | `cardOnClick` / `cardMenuItems` |
| `.alignItems(HorizontalAlign.Start)` | `cardAlignItems: ItemAlign.Start` |

几条容易踩的约定：

- **padding 挂在内部内容容器上**，卡片外层不再有 padding，承载层才能铺满整张卡片（含原 padding 区域）。
- **`cardAlignItems` 默认 `ItemAlign.Center`**：内部用 `Flex` 承载内容，而 `Flex` 的交叉轴默认值是
  `ItemAlign.Start`，与 `Row`（`VerticalAlign.Center`）和 `Column`（`HorizontalAlign.Center`）的默认行为不同，
  不显式指定会让卡片内容贴顶/贴左。
- **需要 `bindSheet()` 的卡片**在 `MaterialCard` 外面再包一层 `.width('100%')` 的 `Column`，
  sheet 绑在这一层上（`$$` 双向绑定与 `@Builder` 参数无法作为普通属性传进自定义组件），
  sheet 的锚点仍是卡片本身的大小。
- **卡片高度写进内容容器**，不再有 `.height()` 挂在卡片上的写法；原来固定高度的信息卡把高度和
  `justifyContent(FlexAlign.Center)` 放到内部 `Column` 上。
- **成排的小卡片关掉材质自带投影**：传 `cardMaterialShadow: false`。材质仍照常渲染，只是不带
  `applyShadow` 那层投影——默认 `true` 时大卡片的投影是加分项，但成排小卡片挨得近，
  投影会在卡间缝隙里叠成一条暗带（选择家庭页就是这么改的）。取舍依据见
  [`docs/沉浸光感Toggle承载方案.md`](docs/沉浸光感Toggle承载方案.md) §8。

### 半模态弹窗（向上弹出的卡片）

弹窗面板和普通卡片遇到的是同一堵墙：`bindSheet` 的 `systemMaterial` 挂在**面板本身**，
而非选择类组件在内容区不生效。所以弹窗内容统一用 `MaterialSheetPanel` 包一层，
由 Toggle 承载层渲染材质，与 `MaterialCard` 完全同源。

```ts
.bindSheet($$this.showXxxSheet, this.xxxSheet(), {
  height: SheetSize.MEDIUM,
  dragBar: true,
  showClose: false,
  // 必须显式透明：BindOptions.backgroundColor 的默认值是 Color.White，
  // 而沉浸光感的视觉层级位于 backgroundColor **之下**，白底会把材质整块盖住。
  backgroundColor: Color.Transparent,
  blurStyle: sheetBlurStyle(),
})
```

两个非直觉点，改弹窗时务必保留：

- **`backgroundColor: Color.Transparent` 不能省。** `SheetOptions extends BindOptions`，
  而 `BindOptions.backgroundColor` 官方标注 `Default value: Color.White`。
  只设 `systemMaterial` 而不放开底色，材质会被白底完全遮住——表现为「弹窗一点光感都没有」。
- **弹窗内容根节点不能自带不透明底色。** 它是承载层的兄弟节点、渲染在其之上，
  写 `.backgroundColor(...)` 同样会盖掉材质。

### 按钮的沉浸光感

按钮统一走 **Toggle 承载层 + 静态材质**，两条都不能少：

```ts
Stack() {
  MaterialCardLayer({ layerRadius: HwRadius.pill })   // 与卡片同源的 Toggle 承载
  Button('确定', { type: ButtonType.Capsule, stateEffect: false })
    .width('100%')                                    // 点击区要铺满，否则只有文字附近可点
    .backgroundColor(Color.Transparent)               // 不透明底色会盖住材质
    .onClick(...)
}
```

- **材质必须是静态的**（只传 `style`）。`ImmersiveMaterial({ style, interactive: true, lightEffect: {} })`
  这个组合实测在 HarmonyOS 7.0.0.105 / API 26 上**完全不渲染**——
  历史上 `applyButtonMaterial` 硬编码了 `interactive: true`，导致「卡片有光感、按钮没有」，
  排查时容易误判成组件类型的问题。`applyButtonMaterial` 现已改为下发静态材质。
- **按钮外面要包 Toggle 承载层。** 普通 `Button` 直接挂 `systemMaterial` 在真机上不稳定，
  包一层 `MaterialCardLayer` 就与卡片走同一条已验证的路径。
- 带 `layoutWeight` 的按钮要把它移到外层 `Stack` 上（`Stack` 内 `layoutWeight` 不生效），
  同时给 `Button` 补 `width('100%')`。

### 用 Toggle 绕过生效范围限制

本文只记录结论；**承载层的完整写法、五条必需属性、逐条踩坑与移植清单**见
[`docs/沉浸光感Toggle承载方案.md`](docs/沉浸光感Toggle承载方案.md)。

### 降级行为

沉浸光感不可用时（API < 26、应用内开关关闭、材质构造失败，或用户在系统设置里关闭材质总开关），
`MaterialCard` 自动回退为 `backgroundBlurStyle(BlurStyle.Thin)` 毛玻璃，界面不会空白。

「外观设置 → 全局沉浸光感」下方会显示一行诊断信息（`materialDiagnostics()`），
形如 `API=26 材质=已构造 系统状态=ENABLE 应用开关=开 承载=生效`，便于真机排查材质为何未生效。

### 已知未覆盖

`FeedbackPage` 的半模态弹窗（`showTutorialSheet`）尚未包 `MaterialSheetPanel`，
面板本身没有光感。其余弹窗均已覆盖。

## 主题色

主题色（全局强调色）的实现方式、生效链路、**必须跟随主题色的组件清单**与移植步骤，
见 [`docs/ThemeColor.md`](docs/ThemeColor.md)。

要点：颜色常量集中在可变对象 `HwColor` 里，靠 `AppStorage['accentColor']` 广播刷新；
`Toggle` / `Slider` 的 `selectedColor` 默认是系统强调色，必须显式覆盖。

## 其它文档

- [`docs/ThemeColor.md`](docs/ThemeColor.md)：主题色实现与移植指南
- [`docs/沉浸光感Toggle承载方案.md`](docs/沉浸光感Toggle承载方案.md)：沉浸光感承载层写法与踩坑
- [`docs/待研究问题.md`](docs/待研究问题.md)：排查记录（含已解决问题与仍未解决的条目）

## 环境要求

- DevEco Studio（含 HarmonyOS SDK，建议 6.x / API 26）。
- 可选的命令行构建需要 `DEVECO_SDK_HOME` 指向 DevEco Studio 的 SDK 目录。

## 构建

> 仓库不包含签名配置。首次构建请在 DevEco Studio 中通过
> `File > Project Structure > Signing Configs` 生成并配置你的签名，否则只能产出未签名 HAP。

### 方式一：DevEco Studio

用 DevEco Studio 打开本项目根目录，同步工程后选择 `entry` 模块构建 HAP。

### 方式二：命令行 hvigor

```powershell
$env:DEVECO_SDK_HOME='C:\Program Files\Huawei\DevEco Studio\sdk'
& 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' `
  --mode module -p product=default -p module=entry@default -p buildMode=debug assembleHap
```

产物路径：

```text
entry/build/default/outputs/default/entry-default-unsigned.hap
entry/build/default/outputs/default/entry-default-signed.hap   # 配置签名后
```

## 测试

```powershell
$env:DEVECO_SDK_HOME='C:\Program Files\Huawei\DevEco Studio\sdk'
& 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' `
  --mode module -p product=default -p module=entry@default -p buildMode=debug test
```

单元测试使用 `@ohos/hypium` 与 `@ohos/hamock`。

## 权限说明

应用声明了以下权限：

- `ohos.permission.INTERNET`：访问小米云 / 米家 API。
- `ohos.permission.STORE_PERSISTENT_DATA`：持久化存储。
- `ohos.permission.VIBRATE`：`utils/Haptic.ets` 的按键触感反馈。

## 已知限制与验证状态

- 米家扫码登录与云 API 路径基于公开的 `Do1e/mijia-api` 仓库实现，算法与端点已落地，但**尚未使用真实账号 / 真实设备响应做过端到端校准**。
- LAN 加密控制（AES / MD5 分组、token/key/iv 派生）与 UDP 协议需要真实设备 token 联调。
- MQTT 事件订阅需要 MIPS 服务地址、端口与证书流程。
- HarmonyOS NEXT 不提供违规的常驻后台通道，后台能力仅限系统允许的原生通知。
- **沉浸光感的 Toggle 承载层依赖系统内部行为**：开关类控件当前不受 `systemMaterial()` 生效约束管控，
  但该行为由系统实现决定，系统更新后可能变化。`MaterialCard` 已内置降级路径，届时会退回毛玻璃而非异常。

## 合规说明

这里有两个不同层面的关系，需要分开看。

**鸿米与鸿米家。** 鸿米是鸿米家（miha）的衍生作品，仓库里包含了鸿米家的源码，并按同一套开源许可证发布，详见下面的「来源与开源许可」。

**鸿米家与小米官方。** 以下内容来自鸿米家项目的说明，鸿米没有改动这部分实现：鸿米家是独立实现，不包含小米官方集成的源码，实现只依据公开的协议事实，以及公开仓库（如 `XiaoMi/ha_xiaomi_home`）中记录的接口信息编写，没有复制其代码。小米官方集成的许可证对把其代码用于开发应用或网站服务等场景有限制，请在使用和分发前自行确认相关授权。

## 免责声明

本项目仅用于学习与技术研究。使用本项目访问小米云 / 米家服务前，请确保遵守小米相关服务条款，并对由此产生的账号、设备与数据安全风险自行负责。

## 来源与开源许可

### 来源

鸿米（miharmony）是基于开源项目 **鸿米家（miha）** 修改而成的衍生作品。

| 项目 | 说明 |
| --- | --- |
| 上游项目 | 鸿米家（miha），基于 HarmonyOS NEXT 的米家（MIoT）控制应用，仓库地址：<https://github.com/MrCashmere/miha_hm> |
| 基于的版本 | 1.1.4-OS |
| 取得方式 | 上游仓库 `main` 分支的源码压缩包 `miha_hm-main.zip` |
| 上游许可证 | GNU General Public License v3.0，见仓库根目录的 `LICENSE` 文件 |

登录、设备控制、局域网通信、设备能力解析、设置与备份等功能的代码来自鸿米家。

### 鸿米做了哪些修改

- 界面按米家风格重新设计：主题、首页设备卡片、房间筛选、设备详情页和应用图标。
- 新增五种桌面卡片，以及应用在前台时向卡片同步设备状态的逻辑。
- 新增长按隐藏设备卡片、桌面卡片的设备选择面板和「我的」里的相关入口。
- 家庭消息的请求方式和失败提示。
- 为了支持桌面卡片，修改了设置存储和应用入口的少量代码。

源文件的版权声明保持不变：来自鸿米家的文件（包括其中被修改过的文件）仍然标注鸿米家项目开发者的版权；鸿米新增的文件标注鸿米项目开发者的版权。

### 许可证

Copyright (C) 2026 鸿米家（miha）项目开发者  
Copyright (C) 2026 鸿米（miharmony）项目开发者（对原作品的修改）

本项目作为鸿米家的衍生作品，沿用其许可证 **GNU General Public License v3.0（GPL v3）** 发布，源文件头部标注的许可证标识为 `GPL-3.0-or-later`。许可全文见仓库根目录的 `LICENSE` 文件。

使用、修改和分发本项目时需要遵守 GPL v3，主要包括：

- 可以自由使用、修改和分发。
- 分发本项目或其修改版本时（包括以安装包形式分发），必须同样以 GPL v3 或更高版本的许可证发布，并向接收者提供对应的源代码。
- 必须保留版权声明和许可证文本，包括鸿米家项目开发者的版权声明。
- 本项目不提供任何担保。

```text
This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program.  If not, see <https://www.gnu.org/licenses/>.
```
