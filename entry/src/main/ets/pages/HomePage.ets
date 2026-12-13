/*
 * 鸿米（miharmony）— HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * Copyright (C) 2026 鸿米家（miha）项目开发者
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import { common, Want } from '@kit.AbilityKit';
import { formInfo, formProvider } from '@kit.FormKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import {
  HdsNavigation,
  HdsNavigationTitleMode,
  ScrollEffectType,
  HdsTabs,
  HdsTabsController,
  hdsMaterial
} from '@kit.UIDesignKit';
import { XiaomiDevice, XiaomiHome, InfoExcludeOption, ALL_HOMES_ID, ALL_HOMES_NAME, LocalScene } from '../models/XiaomiHomeModels';
import { xiaomiDataService } from '../services/XiaomiDataService';
import { localSceneService } from '../services/LocalSceneService';
import { FeedbackLogService } from '../services/FeedbackLogService';
import { Logger } from '../utils/Logger';
import { deviceSymbolFor } from '../utils/DeviceSymbol';
import { DeviceTone, deviceToneFor, toneCardGradient, toneIconColor } from '../utils/DeviceTone';
import { DataSourceState } from '../models/CacheState';
import { XiaomiAuthError } from '../models/XiaomiErrors';
import { DUAL_COLUMN_CARD_WIDTH, HwColor, HwGlassCardColor, HwRadius, HwSpace, onAccentColor, reloadAppTheme, resolvePageBackground, withAlpha } from '../utils/DesignTokens';
import { applyMaterialCarrier, pressLightColor, sheetSystemMaterial, sheetBlurStyle } from '../utils/SystemMaterial';
import { isCelsiusUnit, celsiusToFahrenheit } from '../utils/TemperatureDisplay';
import { MaterialCard, MaterialCardLayer, MaterialSheetPanel, AccentColorSentinel } from '../components/MaterialCard';
import { IconCircleButton } from '../components/IconCircleButton';
import { MasterSwitch } from '../components/MasterSwitch';
import { AppSettingsStore } from '../storage/AppSettingsStore';
import { DeviceOverrideStore } from '../storage/DeviceOverrideStore';
import { DeviceRemovalStore } from '../storage/DeviceRemovalStore';
import { MessageReadStore } from '../storage/MessageReadStore';
import { MijiaMessageItem } from '../cloud/MijiaApiClient';
import { AppBackground } from '../components/AppBackground';
import { DeviceDetailRouteParam, DeviceManageRouteParam } from '../models/NavRouteParams';
import { DeviceController } from '../controllers/DeviceController';
import { DevicePropertyParam, DevicePropertyResult } from '../controllers/DeviceTransport';
import { MIoTSpecInstance } from '../models/MIotSpecModels';
import { RoomStore, UserRoom } from '../storage/RoomStore';
import { CardFormInfo, CardKind, CardStatesSnapshot, EnvironmentData, EnvironmentSensor, QuickCardBinding, QuickCardStore, cardIconFor, cardForms, cardKindNeedsDevice, cardToneFor } from '../storage/QuickCardStore';

/**
 * 各标签页滚动内容顶部预留的高度（不含状态栏）。
 *
 * 内容区从标题栏底下开始布局，所以滚动内容的顶部要留出「标题栏 + 状态栏」的高度。
 * 消息、信息、我的三个页面用的是小标题，必须保留这个高度，否则内容会顶到标题文字上。
 */
const CONTENT_TOP_OFFSET: number = 137;

/**
 * 首页滚动内容顶部预留的高度（不含状态栏）。
 *
 * 首页用的是带家庭名称的大标题，实际高度比上面的值小。首页原来也用 137，
 * 比标题栏的实际高度高出约 65vp，表现为家庭名称和下面的搜索框之间有一大块空白。
 * 只有首页使用这个较小的值。
 */
const HOME_TOP_OFFSET: number = 72;
const BOTTOM_BAR_HEIGHT: number = 56;
const BOTTOM_BAR_MARGIN: number = 12;
const INFO_CARD_HEIGHT: number = 128;
const SIDE_BAR_WIDTH_DEFAULT: number = 96;
const SIDE_BAR_WIDTH_MIN: number = 80;
const SIDE_BAR_WIDTH_MAX: number = 320;
const MAX_CONTENT_WIDTH: number = 1080;

/** 房间筛选 chip 的哨兵 key：分别代表「全部」与「未归类到任何房间」 */
const ROOM_ALL_KEY: string = '__all_rooms__';
const ROOM_UNROOMED_KEY: string = '__unroomed__';

/** 提供桌面卡片的卡片服务名称（见 module.json5） */
const CARD_ABILITY_NAME: string = 'QuickSwitchFormAbility';
/** 已经实现、可以在应用里添加的卡片类型；新增一种卡片后在这里加上它的类型 */
const IMPLEMENTED_CARD_KINDS: string[] = [CardKind.QUICK, CardKind.DEVICE, CardKind.ALL, CardKind.GRID, CardKind.ENV];

/** 设备排序模式持久化键（与设置页共享，保证两处一致） */
const DEVICE_SORT_MODE_KEY: string = 'deviceSortMode';
/** 快捷开关的电源属性与开关状态持久化键：冷启动时按钮即可见、颜色为上次已知状态 */
const QUICK_POWER_PROPS_KEY: string = 'quick_power_props_v1';
const QUICK_POWER_STATES_KEY: string = 'quick_power_states_v1';
/**
 * 快捷开关目标属性。
 * used=false 表示该设备已确认没有可写电源属性（传感器/网关/路由等），
 * 记下来避免每次进首页都重新拉 spec。
 */
interface QuickPowerTarget {
  siid: number;
  piid: number;
  used: boolean;
}

/** 房间候选：云端房间、本地房间、设备自带的 roomName 都先归一化成候选再汇总 */
interface RoomCandidate {
  key: string;
  name: string;
  roomId: string;
  dids: string[];
}

/** 首页房间筛选 chip */
/** 排序方式选项 */
interface SortModeOption {
  key: string;
  label: string;
}

/** 首页设备排序方式：与设备排序按钮、设置页共用同一套 key */
const SORT_MODES: SortModeOption[] = [
  { key: 'smart', label: '在线优先' },
  { key: 'name', label: '按名称' },
  { key: 'room', label: '按房间分组' }
];

/** 设备卡长按菜单的动作项 */
interface DeviceActionItem {
  label: string;
  /** 菜单项图标，用系统符号 */
  icon: Resource;
  action: () => void;
}

interface RoomChip {
  key: string;
  name: string;
  roomId: string;
  dids: string[];
  count: number;
}

interface InfoSpecProperty {
  siid: number;
  piid: number;
  unit: string;
}

interface InfoPropertyTarget {
  did: string;
  name: string;
  roomName: string;
  siid: number;
  piid: number;
  unit: string;
}

interface InfoMetricRange {
  min: number;
  max: number;
  count: number;
  average: number;
}

interface InfoDeviceEntry {
  did: string;
  name: string;
  roomName: string;
  valueText: string;
}

interface InfoMetricResult {
  range: InfoMetricRange;
  entries: InfoDeviceEntry[];
}

interface InfoMetricCardConfig {
  title: string;
  rangeText: string;
  moreText: string;
  /**
   * 点击卡片要执行的动作（打开对应的设备明细弹窗）。
   *
   * 必须通过 cardOnClick 传进 MaterialCard：卡片外壳自带 onClick，
   * 会把事件吞掉，外面再包一层 Column 挂 onClick 是收不到点击的——
   * 这正是此前「信息页卡片点击无反应」的原因。
   */
  action: () => void;
}

@Entry
@Component
struct HomePage {
  @StorageLink('cardsFromTop') cardsFromTop: boolean = true;
  /** 主题色变化时触发重建，让 HwColor.primary 的新值生效 */
  @StorageProp('accentColor') @Watch('onAccentColorChanged') accentColor: string = '';
  /**
   * 主题色流光开关。
   *
   * 底部 HdsTab 那圈流光（barFloatingStyle 的 lightColor）默认是白的，
   * 只有读到这个订阅键，拨开关时底部栏才会重新求值、换色。
   */
  @StorageProp('immersivePressGlow') pressGlowSwitch: boolean = true;
  @StorageLink('homeSmoothSwitch') homeSmoothSwitch: boolean = false;
  @StorageLink('fontMode') fontMode: string = 'system';
  @StorageLink('fontFamilyEn') fontFamilyEn: string = 'system';
  @StorageLink('fontFamilyZh') fontFamilyZh: string = 'system';

  private appFontFamily(content: string): string {
    if (this.fontMode !== 'custom') {
      return 'HarmonyOS Sans';
    }
    const family = this.hasCjk(content) ? this.fontFamilyZh : this.fontFamilyEn;
    return family === 'system' || family.length === 0 ? 'HarmonyOS Sans' : family;
  }

  private hasCjk(content: string): boolean {
    for (let i = 0; i < content.length; i++) {
      const code = content.charCodeAt(i);
      if (code >= 0x4E00 && code <= 0x9FFF) {
        return true;
      }
    }
    return false;
  }
  @StorageLink('fontWeightMode') fontWeightMode: string = 'system';
  @StorageLink('fontWeightValue') fontWeightValue: number = 400;

  private appFontWeight(): number {
    return this.fontWeightMode === 'custom' ? this.fontWeightValue : 400;
  }
  @Provide('pageInfos') pageInfos: NavPathStack = new NavPathStack();
  private tabsController: HdsTabsController = new HdsTabsController();
  private homeScroller: Scroller = new Scroller();
  private mineScroller: Scroller = new Scroller();
  private infoScroller: Scroller = new Scroller();
  private messageScroller: Scroller = new Scroller();
  private allVisibleDevices: XiaomiDevice[] = [];
  private infoFetching: boolean = false;
  @StorageLink('selectedHomeId') selectedHomeId: string = '';
  @StorageLink('selectedHomeName') selectedHomeName: string = '';
  @StorageLink('homeSelectionVersion') @Watch('onHomeSelectionChanged') homeSelectionVersion: number = 0;
  @State homes: XiaomiHome[] = [];
  @State devices: XiaomiDevice[] = [];
  @State loading: boolean = true;
  @State statusMessage: string = '';
  @State errorMessage: string = '';
  @State dataState: DataSourceState = DataSourceState.ONLINE;
  @State activeTab: number = 0;
  @State accountUserId: string = '';
  @State accountNickname: string = '';
  @State accountAvatarUrl: string = '';
  @StorageLink('hideOfflineDevices') @Watch('onHideOfflineDevicesChanged') hideOfflineDevices: boolean = false;
  @StorageLink('dualColumnMode') dualColumnMode: boolean = false;
  /**
   * 游客态：登录页「跳过登录」进入时为 true（只存在于本次会话，见 EntryAbility）。
   *
   * 此时没有账号，「我的」显示「未登录用户」、按钮变成「登录」，并且所有云端拉取
   * 直接跳过——否则无账号时小米接口会抛鉴权错误，把用户又弹回登录页。
   */
  @StorageLink('guestMode') guestMode: boolean = false;
  @StorageLink('autoMultiColumn') autoMultiColumn: boolean = false;
  @StorageProp('isLargeScreen') isLargeScreen: boolean = false;
  @StorageProp('is2in1') is2in1: boolean = false;
  @StorageProp('isWearable') isWearable: boolean = false;
  @StorageProp('currentWidthBreakpoint') @Watch('onBreakpointChange')
  widthBp: WidthBreakpoint = WidthBreakpoint.WIDTH_SM;
  @StorageProp('screenWidthVp') screenWidthVp: number = 0;
  @StorageLink('pcLayoutEnabled') @Watch('onBreakpointChange') pcLayoutEnabled: boolean = false;
  @State isWideScreen: boolean = false;
  @State sideBarWidth: number = SIDE_BAR_WIDTH_DEFAULT;
  @State dragHovered: boolean = false;
  private dragStartWidth: number = SIDE_BAR_WIDTH_DEFAULT;
  @StorageLink('temperatureFahrenheit') @Watch('onTemperatureUnitChanged') temperatureFahrenheit: boolean = false;
  @StorageProp('navigationBarHeight') navigationBarHeight: number = 0;
  @StorageProp('isDarkMode') isDarkMode: boolean = false;
  /** 沉浸光感是否开启：房间筛选胶囊的外观随之切换 */
  @StorageProp('immersiveLightEnabled') immersiveLightOn: boolean = false;
  /** 页面底色（由 applyAppTheme 发布）。订阅它而不是读 HwColor 属性，见 docs/ThemeColor.md §7.8 */
  @StorageProp('pageBackground') pageBackground: string = '';
  @StorageLink('infoExcludedDevices') infoExcludedDevices: string[] = [];
  @StorageLink('backgroundImage') wallpaperImage: string = '';
  @StorageLink('infoShowMoreContent') infoShowMoreContent: boolean = true;
  @StorageLink('sortDevicesByRoom') @Watch('onSortDevicesByRoomChanged') sortDevicesByRoom: boolean = false;
  /** 采集页概览区开关，对应设置页「首页概览卡片」 */
  @StorageLink('showOverviewCards') showOverviewCards: boolean = true;
  @StorageProp('statusBarHeight') statusBarHeight: number = 0;
  @StorageLink('defaultHomeTab') defaultHomeTab: string = 'home';
  @StorageLink('infoRefreshInterval') @Watch('onInfoRefreshIntervalChanged') infoRefreshInterval: string = '30';
  @State localRooms: UserRoom[] = [];

  // ---- 首页检索 / 房间筛选 ----
  @State searchKeyword: string = '';
  /** 经「本地移除过滤 → 房间 chip → 关键词」三道筛选后的最终列表，ForEach 只渲染它 */
  @State filteredDevices: XiaomiDevice[] = [];
  @State selectedRoomKey: string = ROOM_ALL_KEY;
  @State roomChips: RoomChip[] = [];

  // ---- 设备排序 / 置顶 / 改名 ----
  @State deviceSortMode: string = 'smart';
  @State favoriteDevices: string[] = [];
  /** 显示名覆盖的内存副本：@State 是为了让改名后列表立刻重绘 */
  @State nameOverrides: Record<string, string> = {};
  @State showRenameSheet: boolean = false;
  @State showFavoriteSheet: boolean = false;
  @State renameDid: string = '';
  @State renameValue: string = '';

  // ---- 快捷开关 ----
  @State quickPowerStates: Record<string, boolean> = {};
  /**
   * 每台设备开关状态的读取时间（毫秒时间戳）。
   *
   * 发布给桌面卡片的设备状态带有这个时间：应用刷新某一台设备失败时，它的时间仍是旧的，
   * 卡片会自己联网核对，不会把旧状态当成当前状态。
   */
  private quickPowerReadAt: Map<string, number> = new Map();
  /** 上一次发布给桌面卡片的设备状态（只含内容）；没有变化时不重复发布 */
  private lastCardStatesSignature: string = '';
  /**
   * 渲染依赖计数器：电源属性在后台异步解析完成后自增，触发设备卡里
   * 「是否显示快捷开关」的条件重新求值（属性表本身是 Map，改它不会触发重绘）。
   */
  @State quickPowerVersion: number = 0;
  private quickPowerTargets: Map<string, QuickPowerTarget> = new Map();
  /** 详情页点击与快捷开关点击共处一张卡：标记本次点击已被开关消费 */
  private quickSwitchTapHandled: boolean = false;
  /** 「全部开关」正在批量下发：期间开关置灰，避免重复点击 */
  @State allSwitchBusy: boolean = false;

  // ---- 隐藏卡片 / 下拉刷新 / 骨架屏 ----
  /** 云端拉回的完整设备列表（未套用「隐藏卡片」记录），用来列出被隐藏的设备 */
  private allCloudDevices: XiaomiDevice[] = []
  /** 当前家庭里被隐藏的设备。是 @State，隐藏或恢复后标题下的提示会立即更新 */
  @State hiddenDeviceList: XiaomiDevice[] = [];
  /** 「已隐藏的设备」恢复面板的可见性 */
  @State showHiddenSheet: boolean = false;
  /** 「选择卡片类型」面板的可见性 */
  @State showCardTypeSheet: boolean = false;
  /** 要为哪一种卡片选择设备（添加新卡片时使用） */
  @State quickCardKind: string = CardKind.QUICK;
  /** 「桌面卡片」设备选择面板的可见性 */
  @State showQuickCardSheet: boolean = false;
  /** 正在为哪张桌面卡片选择设备；为空表示为接下来要添加的新卡片选择设备 */
  @State quickCardFormId: string = '';
  /** 多设备卡片（全部设备卡、设备网格卡）的设备选择面板的可见性 */
  @State showQuickCardGroupSheet: boolean = false;
  /** 多设备卡片的设备选择面板里已经勾选的设备编号 */
  @State quickCardGroupDids: string[] = [];
  // ---- 家庭消息（云端告警）----
  @State cloudMessages: MijiaMessageItem[] = [];
  /** 长按设备弹窗：当前设备与可见性 */
  @State showDeviceActionSheet: boolean = false;
  /** 排序选择面板可见性（自定义面板，替代系统 showActionSheet） */
  @State showSortSheet: boolean = false;
  @State actionDevice: XiaomiDevice | null = null;
  @State messageLoading: boolean = false;
  /** 最近一次读取家庭消息是否失败：失败且没有可显示的消息时，页面说明读取失败而不是显示「暂无家庭消息」 */
  @State messageLoadFailed: boolean = false;
  /** 已读消息 id：用于在列表上区分未读，持久化在 MessageReadStore */
  @State readMessageIds: string[] = [];
  @State homeRefreshing: boolean = false;
  @State homeRefreshText: string = '下拉刷新';
  @State skeletonPlaceholders: number[] = [0, 1, 2, 3, 4, 5];
  /**
   * 快捷开关要按设备拉 spec + 读属性，是长串异步任务。
   * 离开页面后这些任务仍会返回，必须靠这个标志把它们挡在 setState 之前，
   * 否则会对已销毁的组件写状态。
   */
  private pageAlive: boolean = true;

  private pendingDeviceDid: string = '';
  private infoRefreshTimer: number = -1;
  private lastInfoRefreshAt: number = 0;
  @State infoLoading: boolean = false;
  @State infoError: string = '';
  @State temperatureRangeText: string = '--';
  @State humidityRangeText: string = '--';
  @State pm25RangeText: string = '--';
  @State temperatureMoreText: string = '';
  @State humidityMoreText: string = '';
  @State pm25MoreText: string = '';
  @State onDeviceCount: number = 0;
  @State infoDeviceCount: number = 0;
  @State temperatureDevices: InfoDeviceEntry[] = [];
  @State humidityDevices: InfoDeviceEntry[] = [];
  @State pm25Devices: InfoDeviceEntry[] = [];
  @State onDevices: InfoDeviceEntry[] = [];
  @State showTemperatureSheet: boolean = false;
  @State showHumiditySheet: boolean = false;
  @State showPm25Sheet: boolean = false;
  @State showOnSheet: boolean = false;
  @State showExcludeSheet: boolean = false;
  @State showFamilySheet: boolean = false;
  /**
   * 通知直达：EntryAbility 冷启动解析 want 里的设备 did 写进该键。
   * 冷启动时值可能早于本页构建，所以除了 @Watch 还要在 aboutToAppear 主动消费一次。
   */
  @StorageProp('pendingDeviceDetailDid') @Watch('onPendingDeviceDidChanged') pendingDeviceDetailDid: string = '';
  /** 从桌面卡片点入时待处理的卡片编号（见 EntryAbility.handleQuickCardWant），由下面的面板消费 */
  @StorageProp('pendingQuickCardFormId') @Watch('onPendingQuickCardChanged') pendingQuickCardFormId: string = '';
  /** 点按桌面卡片进入应用时，卡片页面报告的自己属于哪一种类型（只有多设备卡片会报告） */
  @StorageProp('pendingQuickCardKind') pendingQuickCardKind: string = '';
  @StorageProp('pendingQuickCardVersion') @Watch('onPendingQuickCardChanged') pendingQuickCardVersion: number = 0;

  /** 主题色变了：HwColor 是模块级对象，改属性不会触发刷新，靠这里重建页面 */
  onAccentColorChanged(): void {
    reloadAppTheme();
  }

  /**
   * 开关的选中色。
   * 读 accentColor 建立依赖：直接写 HwColor.primary 在切主题色后不会重新求值，
   * 开关会停留在旧色。
   */
  private accentOrPrimary(): string {
    return this.accentColor.length > 0 ? this.accentColor : HwColor.primary;
  }

  aboutToAppear(): void {
    this.readMessageIds = MessageReadStore.loadReadIds();
    FeedbackLogService.setCurrentPage('首页');
    this.pageAlive = true;
    this.onBreakpointChange();
    this.localRooms = RoomStore.loadRooms();
    this.loadDeviceOverrides();
    // 快捷开关：先恢复上次的电源属性与状态，按钮冷启动立即可见
    this.loadPersistedQuickPower();
    this.loadData(true);
    this.loadAccount();
    // 启动时静默读取一次「信息」页的数据：环境卡显示的就是这份数据
    if (!this.guestMode) {
      this.loadInfoData(true);
    }
    this.consumePendingDeviceDetail();
    this.consumePendingQuickCard();
    // 启动时刷新桌面卡片：让已有卡片读到最新的设备状态
    this.reloadQuickCards('');
    if (this.defaultHomeTab === 'info' && !this.isWearable && !this.guestMode) {
      this.activeTab = 1;
      this.refreshInfoOnEnter();
      this.startInfoRefreshTimer();
    }
    // 本地智能定时：首页在整个前台生命周期内常驻，心跳挂在这里最稳。
    // 到点后由服务自己执行动作，这里只负责把「已执行」提示出来。
    localSceneService.onFired = (scene: LocalScene): void => {
      if (this.pageAlive) {
        this.getUIContext().getPromptAction().showToast({ message: `已执行「${scene.name}」` });
      }
    };
    localSceneService.start();
  }

  aboutToDisappear(): void {
    this.pageAlive = false;
    this.stopInfoRefreshTimer();
    // 首页是应用的主容器，它退场说明应用已离开前台；本地智能定时随之停摆
    localSceneService.stop();
  }

  onPageShow(): void {
    this.localRooms = RoomStore.loadRooms();
    // 详情页/设置页可能改了本地名、置顶或排序模式，返回时必须重新读盘再重排
    this.loadDeviceOverrides();
    this.applyDeviceVisibility();
    this.loadQuickSwitchStates();
  }

  onHideOfflineDevicesChanged(): void {
    this.applyDeviceVisibility();
  }

  /** 房间分组开关在设置页被改动后，首页排序语义要跟着切（与 deviceSortMode 双向同步） */
  onSortDevicesByRoomChanged(): void {
    const nextMode = this.sortDevicesByRoom ? 'room' : 'smart';
    if (nextMode !== this.deviceSortMode) {
      this.deviceSortMode = nextMode;
      AppSettingsStore.setString(DEVICE_SORT_MODE_KEY, nextMode);
    }
    this.applyDeviceVisibility();
  }

  private applyDeviceVisibility(): void {
    // 重新套用「隐藏卡片」记录：长按隐藏或恢复后不必等下一次云端拉取就立即生效
    let visible = DeviceRemovalStore.filter(this.allVisibleDevices);
    if (this.hideOfflineDevices) {
      visible = visible.filter((device: XiaomiDevice) => device.online);
    }
    this.devices = this.sortVisibleDevices(visible);
    // 设备集合变了，房间 chip 的计数与命中范围必须同步重建，否则筛选会选中已消失的房间
    this.rebuildRoomChips();
    if (this.selectedRoomKey !== ROOM_ALL_KEY && this.findRoomChip(this.selectedRoomKey) === null) {
      this.selectedRoomKey = ROOM_ALL_KEY;
    }
    this.updateFilteredDevices();
    this.refreshHiddenDevices();
    // 显示多台设备的桌面卡片用的是首页的设备清单：隐藏或恢复设备后立即同步。
    // 启动时设备列表还没有读到，这时不发布，避免把空清单发给卡片
    if (this.allCloudDevices.length > 0) {
      this.publishCardDevices();
    }
  }

  async loadData(forceRefresh: boolean, silent: boolean = false): Promise<void> {
    // 游客态（跳过登录）：没有账号可拉，直接收尾。
    // 这里必须提前返回而不是让它去请求：无账号时云端会抛 XiaomiAuthError，
    // 下面的 catch 会把人弹回登录页，「跳过登录」就白点了。
    if (this.guestMode) {
      this.loading = false;
      this.errorMessage = '';
      this.statusMessage = '未登录，登录后可同步米家设备';
      this.devices = [];
      this.allVisibleDevices = [];
      this.updateFilteredDevices();
      return;
    }
    if (!silent) {
      this.loading = true;
    }
    this.errorMessage = '';
    this.statusMessage = '';
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const snapshot = await xiaomiDataService.getHomeSnapshot(context, forceRefresh);
      const homes = JSON.parse(snapshot.homesJson) as XiaomiHome[];
      const deviceMap = JSON.parse(snapshot.devicesJson) as Record<string, XiaomiDevice>;
      this.dataState = snapshot.state;
      this.homes = homes;
      if (this.selectedHomeId.length === 0 && homes.length > 0) {
        this.selectedHomeId = homes[0].homeId;
        this.selectedHomeName = homes[0].name;
        AppSettingsStore.setString('selectedHomeId', homes[0].homeId);
        AppSettingsStore.setString('selectedHomeName', homes[0].name);
      }
      const allDevices: XiaomiDevice[] = [];
      const dids = Object.keys(deviceMap);
      for (let i = 0; i < dids.length; i++) {
        allDevices.push(deviceMap[dids[i]]);
      }
      let visibleDevices: XiaomiDevice[] = [];
      if (this.selectedHomeId.length === 0) {
        visibleDevices = [];
      } else if (this.selectedHomeId === ALL_HOMES_ID) {
        visibleDevices = allDevices;
      } else {
        visibleDevices = allDevices.filter((device: XiaomiDevice) => device.homeId === this.selectedHomeId);
      }
      // 本地移除的设备在首页（以及信息页统计口径）里彻底不出现
      // 记下过滤前的完整列表：恢复面板要靠它列出被隐藏的设备
      this.allCloudDevices = allDevices;
      visibleDevices = DeviceRemovalStore.filter(visibleDevices);
      this.allVisibleDevices = visibleDevices;
      let displayDevices: XiaomiDevice[] = [];
      if (this.hideOfflineDevices) {
        displayDevices = visibleDevices.filter((device: XiaomiDevice) => device.online);
      } else {
        displayDevices = visibleDevices;
      }
      this.devices = this.sortVisibleDevices(displayDevices);
      this.rebuildRoomChips();
      if (this.selectedRoomKey !== ROOM_ALL_KEY && this.findRoomChip(this.selectedRoomKey) === null) {
        this.selectedRoomKey = ROOM_ALL_KEY;
      }
      // 家庭确定后异步拉消息，不阻塞首屏列表渲染
      this.loadCloudMessages();
      this.updateFilteredDevices();
      // 快捷开关属性解析是网络活，放到列表渲染之后异步跑，不阻塞首页出图
      this.loadQuickSwitchStates();
      FeedbackLogService.recordOperation('PAGE',
        `首页设备列表: 共 ${displayDevices.length} 台，${this.deviceListSummary(displayDevices)}`);
      const excludeOptions: InfoExcludeOption[] = [];
      for (let i = 0; i < displayDevices.length; i++) {
        excludeOptions.push({
          did: displayDevices[i].did,
          name: this.homeDisplayName(displayDevices[i]),
          roomName: displayDevices[i].roomName
        });
      }
      AppStorage.setOrCreate('infoDeviceOptions', excludeOptions);

      if (this.selectedHomeId.length === 0) {
        this.statusMessage = '请先选择家庭';
      } else if (this.dataState === DataSourceState.STALE) {
        this.statusMessage = '网络不可用，当前显示过期缓存';
      } else if (this.dataState === DataSourceState.CACHED) {
        this.statusMessage = '网络不可用，当前显示最近缓存';
      } else if (this.devices.length === 0) {
        this.statusMessage = this.selectedHomeId === ALL_HOMES_ID ? '没有设备' : '当前家庭没有设备';
      }
    } catch (err) {
      this.errorMessage = err instanceof Error ? err.message : '加载家庭数据失败';
      Logger.error('load home data failed, %{public}s', this.errorMessage);
      if (err instanceof XiaomiAuthError) {
        await xiaomiDataService.clearSession();
        // 游客态本来就没有账号，不能因为「没有鉴权信息」再把人弹回登录页
        if (!this.guestMode) {
          this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
        }
      }
    } finally {
      if (!silent) {
        this.loading = false;
      }
    }
  }

  async loadAccount(): Promise<void> {
    try {
      const auth = await xiaomiDataService.getMijiaAuth();
      if (auth !== null) {
        this.accountUserId = auth.userId;
      }
      const profile = await xiaomiDataService.getUserProfile();
      if (profile !== null) {
        this.accountNickname = profile.nickname;
        this.accountAvatarUrl = profile.avatarUrl;
      } else {
        this.accountNickname = '';
        this.accountAvatarUrl = '';
      }
    } catch (err) {
      this.accountUserId = '';
      this.accountNickname = '';
      this.accountAvatarUrl = '';
    }
  }

  onHomeSelectionChanged(): void {
    if (this.selectedHomeId.length > 0) {
      this.loadData(true);
    }
  }

  /**
   * 切换家庭：跳到「选择家庭」页（`pages/FamilySelectPage`）。
   *
   * 该页选完会写 selectedHomeId / selectedHomeName 并把 homeSelectionVersion +1，
   * 然后 router.back()；首页订阅了 homeSelectionVersion（onHomeSelectionChanged），
   * 收到通知会自动重新拉数据，所以这里 push 出去即可，不需要再回传结果。
   */
  private openFamilySelectPage(): void {
    // 游客态没有账号，家庭列表一定拉不到：先在入口说清楚，
    // 免得跳过去只看到一句「not authenticated」
    if (this.guestMode) {
      this.getUIContext().getPromptAction().showToast({ message: '未登录，登录后可切换家庭' });
      return;
    }
    try {
      FeedbackLogService.recordOperation('UI', '打开选择家庭页');
      this.getUIContext().getRouter().pushUrl({ url: 'pages/FamilySelectPage' });
    } catch (err) {
      Logger.error('open family select page failed, %{public}s',
        err instanceof Error ? err.message : String(err));
    }
  }

  /** 「我的」账号行的标题：游客态显示「未登录用户」，不再谎称已登录 */
  private accountTitle(): string {
    if (this.accountNickname.length > 0) {
      return this.accountNickname;
    }
    return this.guestMode ? '未登录用户' : '已登录用户';
  }

  /** 「我的」账号行的副标题：游客态没有 uid，给一句「登录有什么好处」而不是「未获取到账号」 */
  private accountSubtitle(): string {
    if (this.accountUserId.length > 0) {
      return this.accountUserId;
    }
    return this.guestMode ? '登录后可同步米家设备' : '未获取到账号';
  }

  /** 账号行动作文案：已登录是「退出登录」，游客态是「登录」 */
  private accountActionLabel(): string {
    return this.guestMode ? '登录' : '退出登录';
  }

  private accountActionColor(): string {
    return this.guestMode ? this.accentOrPrimary() : HwColor.danger;
  }

  /** 账号行点击：游客态回登录页，已登录走退出确认 */
  private onAccountAction(): void {
    if (this.guestMode) {
      this.openLoginPage();
      return;
    }
    this.showLogoutDialog();
  }

  /** 游客态点「登录」：回登录页继续扫码，游客标记由登录成功后清除 */
  private openLoginPage(): void {
    FeedbackLogService.recordOperation('UI', '未登录用户点击登录');
    this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
  }

  showLogoutDialog(): void {
    this.getUIContext().showAlertDialog({
      title: '退出登录',
      message: '确定要退出当前账号吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '退出',
        fontColor: HwColor.danger,
        action: () => {
          this.confirmLogout();
        }
      }
    });
  }

  async confirmLogout(): Promise<void> {
    FeedbackLogService.recordOperation('UI', '退出登录');
    await xiaomiDataService.clearSession();
    this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
  }

  async loadInfoData(silent: boolean = false): Promise<void> {
    if (this.infoFetching) {
      return;
    }
    // 游客态：没有账号可查，收起加载态并给出说明。
    // 这里同样不能让它去请求，否则 XiaomiAuthError 会把人弹回登录页。
    if (this.guestMode) {
      this.infoLoading = false;
      this.infoError = '未登录，登录后可查看设备信息统计';
      return;
    }
    this.infoFetching = true;
    if (!silent) {
      this.infoLoading = true;
      this.infoError = '';
      this.temperatureRangeText = '--';
      this.humidityRangeText = '--';
      this.pm25RangeText = '--';
      this.temperatureMoreText = '';
      this.humidityMoreText = '';
      this.pm25MoreText = '';
      this.onDeviceCount = 0;
      this.temperatureDevices = [];
      this.humidityDevices = [];
      this.pm25Devices = [];
      this.onDevices = [];
      this.infoDeviceCount = 0;
    }
    try {
      let familyDevices = this.devices;
      if (familyDevices.length === 0) {
        await this.loadData(false);
        familyDevices = this.devices;
      }
      const temperatureTargets: InfoPropertyTarget[] = [];
      const humidityTargets: InfoPropertyTarget[] = [];
      const pm25Targets: InfoPropertyTarget[] = [];
      const switchTargets: InfoPropertyTarget[] = [];
      for (let i = 0; i < familyDevices.length; i++) {
        const device = familyDevices[i];
        if (!device.online) {
          continue;
        }
        if (this.isDeviceExcluded(device.did)) {
          continue;
        }
        let spec: MIoTSpecInstance;
        try {
          spec = await xiaomiDataService.getDeviceSpecForDevice(device);
        } catch (err) {
          Logger.warn('load info spec failed for %{public}s, %{public}s',
            device.did, err instanceof Error ? err.message : String(err));
          continue;
        }
        const temperatureProp = this.findInfoProperty(spec, ['temperature'],
          ['target', 'set', 'color-temperature', 'colour-temperature', 'color temperature',
            'colour temperature', 'color.temperature', 'colour.temperature'],
          ['kelvin', 'k']);
        if (temperatureProp !== null) {
          const temperatureTarget: InfoPropertyTarget = {
            did: device.did,
            name: device.name,
            roomName: device.roomName,
            siid: temperatureProp.siid,
            piid: temperatureProp.piid,
            unit: temperatureProp.unit
          };
          temperatureTargets.push(temperatureTarget);
        }
        const humidityProp = this.findInfoProperty(spec, ['humidity'], ['target', 'set'], []);
        if (humidityProp !== null) {
          const humidityTarget: InfoPropertyTarget = {
            did: device.did,
            name: device.name,
            roomName: device.roomName,
            siid: humidityProp.siid,
            piid: humidityProp.piid,
            unit: humidityProp.unit
          };
          humidityTargets.push(humidityTarget);
        }
        const pm25Prop = this.findInfoProperty(spec, ['pm2.5'], [], []);
        if (pm25Prop !== null) {
          const pm25Target: InfoPropertyTarget = {
            did: device.did,
            name: device.name,
            roomName: device.roomName,
            siid: pm25Prop.siid,
            piid: pm25Prop.piid,
            unit: pm25Prop.unit
          };
          pm25Targets.push(pm25Target);
        }
        const switchProp = this.findSwitchProperty(spec);
        if (switchProp !== null) {
          const switchTarget: InfoPropertyTarget = {
            did: device.did,
            name: device.name,
            roomName: device.roomName,
            siid: switchProp.siid,
            piid: switchProp.piid,
            unit: ''
          };
          switchTargets.push(switchTarget);
        }
      }
      this.infoDeviceCount = temperatureTargets.length + humidityTargets.length +
        pm25Targets.length + switchTargets.length;
      const controller = await xiaomiDataService.getDeviceController();
      const temperatureResult = await this.fetchInfoMetric(controller, temperatureTargets);
      const humidityResult = await this.fetchInfoMetric(controller, humidityTargets);
      const pm25Result = await this.fetchInfoMetric(controller, pm25Targets);
      this.temperatureRangeText = this.formatInfoRange(temperatureResult.range,
        this.infoUnitText(this.firstTargetUnit(temperatureTargets)));
      this.humidityRangeText = this.formatInfoRange(humidityResult.range,
        this.infoUnitText(this.firstTargetUnit(humidityTargets)));
      this.pm25RangeText = this.formatInfoRange(pm25Result.range,
        this.infoUnitText(this.firstTargetUnit(pm25Targets)));
      this.temperatureMoreText = this.formatInfoMore(temperatureResult.range,
        temperatureTargets.length, this.firstTargetUnit(temperatureTargets));
      this.humidityMoreText = this.formatInfoMore(humidityResult.range,
        humidityTargets.length, this.firstTargetUnit(humidityTargets));
      this.pm25MoreText = this.formatInfoMore(pm25Result.range,
        pm25Targets.length, this.firstTargetUnit(pm25Targets));
      this.temperatureDevices = temperatureResult.entries;
      this.humidityDevices = humidityResult.entries;
      this.pm25Devices = pm25Result.entries;
      const onEntries = await this.fetchSwitchOnDevices(controller, switchTargets);
      this.onDevices = onEntries;
      this.onDeviceCount = onEntries.length;
      // 先发布传感器清单：应用不在前台时，环境卡按这份清单自己读取传感器
      this.publishEnvironmentSensors(temperatureTargets, humidityTargets, pm25Targets);
      this.publishEnvironment(temperatureResult, humidityResult, pm25Result,
        this.firstTargetUnit(temperatureTargets));
      // 数据的采集时间每次都会变，卡片上的「多久前更新」要跟着变，所以每次都刷新环境卡
      this.reloadQuickCards(this.cardFormOf(CardKind.ENV).name);
      FeedbackLogService.recordOperation('PAGE',
        `信息页内容: 温度=${this.temperatureRangeText} 湿度=${this.humidityRangeText} PM2.5=${this.pm25RangeText} 在线设备=${this.onDeviceCount} 设备总数=${familyDevices.length}`);
    } catch (err) {
      if (!silent) {
        this.infoError = err instanceof Error ? err.message : '加载信息页数据失败';
      }
      Logger.error('load info data failed, %{public}s',
        err instanceof Error ? err.message : String(err));
      if (err instanceof XiaomiAuthError) {
        await xiaomiDataService.clearSession();
        if (!this.guestMode) {
          this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
        }
      }
    } finally {
      this.infoFetching = false;
      if (!silent) {
        this.infoLoading = false;
      }
    }
  }

  private deviceListSummary(devices: XiaomiDevice[]): string {
    const parts: string[] = [];
    for (let i = 0; i < devices.length; i++) {
      const device = devices[i];
      parts.push(`${device.name}(${device.did},${device.online ? '在线' : '离线'},${device.roomName})`);
    }
    return parts.join(' | ');
  }

  private findInfoProperty(
    spec: MIoTSpecInstance,
    keywords: string[],
    excludes: string[],
    excludeUnits: string[]
  ): InfoSpecProperty | null {
    for (let i = 0; i < spec.services.length; i++) {
      const service = spec.services[i];
      for (let j = 0; j < service.properties.length; j++) {
        const prop = service.properties[j];
        if (!prop.readable) {
          continue;
        }
        const format = prop.format.toLowerCase();
        if (format !== 'float' && format !== 'int') {
          continue;
        }
        const unitKey = prop.unit.trim().toLowerCase();
        let unitExcluded = false;
        for (let u = 0; u < excludeUnits.length; u++) {
          if (unitKey === excludeUnits[u]) {
            unitExcluded = true;
            break;
          }
        }
        if (unitExcluded) {
          continue;
        }
        const text = `${prop.name} ${prop.description} ${prop.type} ${prop.unit}`.toLowerCase()
          .split('_').join('.');
        let matched = false;
        for (let k = 0; k < keywords.length; k++) {
          if (text.includes(keywords[k])) {
            matched = true;
            break;
          }
        }
        if (!matched) {
          continue;
        }
        let excluded = false;
        for (let m = 0; m < excludes.length; m++) {
          if (text.includes(excludes[m])) {
            excluded = true;
            break;
          }
        }
        if (excluded) {
          continue;
        }
        return {
          siid: service.iid,
          piid: prop.iid,
          unit: prop.unit
        };
      }
    }
    return null;
  }

  private findSwitchProperty(spec: MIoTSpecInstance): InfoSpecProperty | null {
    for (let i = 0; i < spec.services.length; i++) {
      const service = spec.services[i];
      for (let j = 0; j < service.properties.length; j++) {
        const prop = service.properties[j];
        if (!prop.readable) {
          continue;
        }
        if (prop.format.toLowerCase() !== 'bool') {
          continue;
        }
        const text = `${prop.name} ${prop.description} ${prop.type}`.toLowerCase();
        const isPowerSwitch = text.includes('switch') || text.includes('power') ||
          prop.name === 'on';
        if (!isPowerSwitch) {
          continue;
        }
        if (text.includes('lock') || text.includes('physical control')) {
          continue;
        }
        return {
          siid: service.iid,
          piid: prop.iid,
          unit: ''
        };
      }
    }
    return null;
  }

  private async fetchSwitchOnDevices(
    controller: DeviceController,
    targets: InfoPropertyTarget[]
  ): Promise<InfoDeviceEntry[]> {
    if (targets.length === 0) {
      return [];
    }
    const params: DevicePropertyParam[] = [];
    for (let i = 0; i < targets.length; i++) {
      const param: DevicePropertyParam = {
        did: targets[i].did,
        siid: targets[i].siid,
        piid: targets[i].piid
      };
      params.push(param);
    }
    let results: DevicePropertyResult[] = [];
    try {
      results = await controller.getProperties(targets[0].did, params);
    } catch (err) {
      Logger.warn('fetch switch properties failed, %{public}s',
        err instanceof Error ? err.message : String(err));
    }
    const valueMap = new Map<string, Object | undefined>();
    for (let i = 0; i < results.length; i++) {
      const key = `${String(results[i].did)}.${results[i].siid}.${results[i].piid}`;
      valueMap.set(key, results[i].value);
    }
    const entries: InfoDeviceEntry[] = [];
    for (let i = 0; i < targets.length; i++) {
      const target = targets[i];
      const key = `${target.did}.${target.siid}.${target.piid}`;
      if (!this.isOnValue(valueMap.get(key))) {
        continue;
      }
      const entry: InfoDeviceEntry = {
        did: target.did,
        name: target.name,
        roomName: target.roomName,
        valueText: '开启'
      };
      entries.push(entry);
    }
    return entries;
  }

  private isOnValue(value: Object | undefined): boolean {
    return value === true || value === 1 || value === 'true' || value === '1';
  }

  private async fetchInfoMetric(
    controller: DeviceController,
    targets: InfoPropertyTarget[]
  ): Promise<InfoMetricResult> {
    if (targets.length === 0) {
      return {
        range: { min: 0, max: 0, count: 0, average: 0 },
        entries: []
      };
    }
    const params: DevicePropertyParam[] = [];
    for (let i = 0; i < targets.length; i++) {
      const param: DevicePropertyParam = {
        did: targets[i].did,
        siid: targets[i].siid,
        piid: targets[i].piid
      };
      params.push(param);
    }
    let results: DevicePropertyResult[] = [];
    try {
      results = await controller.getProperties(targets[0].did, params);
    } catch (err) {
      Logger.warn('fetch info properties failed, %{public}s',
        err instanceof Error ? err.message : String(err));
    }
    const valueMap = new Map<string, Object | undefined>();
    for (let i = 0; i < results.length; i++) {
      const key = `${String(results[i].did)}.${results[i].siid}.${results[i].piid}`;
      valueMap.set(key, results[i].value);
    }
    const entries: InfoDeviceEntry[] = [];
    let min = 0;
    let max = 0;
    let count = 0;
    let sum = 0;
    for (let i = 0; i < targets.length; i++) {
      const target = targets[i];
      const key = `${target.did}.${target.siid}.${target.piid}`;
      const value = Number(valueMap.get(key));
      if (Number.isNaN(value)) {
        continue;
      }
      const displayValue = this.displayTemperature(value, target.unit);
      const entry: InfoDeviceEntry = {
        did: target.did,
        name: target.name,
        roomName: target.roomName,
        valueText: `${this.formatInfoValue(displayValue)}${this.infoUnitText(this.displayTemperatureUnit(target.unit))}`
      };
      entries.push(entry);
      if (count === 0) {
        min = value;
        max = value;
      } else {
        min = Math.min(min, value);
        max = Math.max(max, value);
      }
      count++;
      sum += value;
    }
    let range: InfoMetricRange = { min: 0, max: 0, count: 0, average: 0 };
    if (count > 0) {
      range = { min: min, max: max, count: count, average: sum / count };
    }
    return {
      range: range,
      entries: entries
    };
  }

  private formatInfoRange(range: InfoMetricRange, unit: string): string {
    if (range.count === 0) {
      return '--';
    }
    const minText = this.formatInfoValue(this.displayTemperature(range.min, unit));
    const maxText = this.formatInfoValue(this.displayTemperature(range.max, unit));
    const displayUnit = this.infoUnitText(this.displayTemperatureUnit(unit));
    if (displayUnit.length === 0) {
      return `${minText} - ${maxText}`;
    }
    return `${minText}${displayUnit} - ${maxText}${displayUnit}`;
  }

  private formatInfoMore(range: InfoMetricRange, deviceCount: number, unit: string): string {
    if (deviceCount === 0 || range.count === 0) {
      return '';
    }
    const average = this.displayTemperature(range.average, unit);
    const displayUnit = this.infoUnitText(this.displayTemperatureUnit(unit));
    return `共 ${deviceCount} 台设备 · 平均 ${average.toFixed(1)}${displayUnit}`;
  }

  private formatInfoValue(value: number): string {
    return Number.isInteger(value) ? String(value) : value.toFixed(1);
  }

  private firstTargetUnit(targets: InfoPropertyTarget[]): string {
    return targets.length > 0 ? targets[0].unit : '';
  }

  private displayTemperature(value: number, unit: string): number {
    if (!this.temperatureFahrenheit) {
      return value;
    }
    return isCelsiusUnit(unit) ? celsiusToFahrenheit(value) : value;
  }

  private displayTemperatureUnit(unit: string): string {
    if (!this.temperatureFahrenheit) {
      return unit;
    }
    return isCelsiusUnit(unit) ? 'fahrenheit' : unit;
  }

  private infoUnitText(unit: string): string {
    const key = unit.trim().toLowerCase();
    if (key === 'celsius') {
      return '°C';
    }
    if (key === 'fahrenheit') {
      return '°F';
    }
    if (key === 'percentage' || key === 'percent') {
      return '%';
    }
    if (key === 'ug/m3' || key === 'ug/m³') {
      return 'μg/m³';
    }
    return unit;
  }

  private openDeviceFromSheet(did: string): void {
    if (this.pendingDeviceDid.length > 0) {
      return;
    }
    this.pendingDeviceDid = did;
    this.closeInfoSheets();
    setTimeout(() => {
      this.pendingDeviceDid = '';
      this.pageInfos.pushPathByName('deviceDetail', new DeviceDetailRouteParam(did));
    }, 300);
  }

  private closeInfoSheets(): void {
    this.showTemperatureSheet = false;
    this.showHumiditySheet = false;
    this.showPm25Sheet = false;
    this.showOnSheet = false;
  }

  private isDeviceExcluded(did: string): boolean {
    return this.infoExcludedDevices.indexOf(did) >= 0;
  }

  private setDeviceExcluded(did: string, excluded: boolean): void {
    const next: string[] = this.infoExcludedDevices.slice();
    const idx = next.indexOf(did);
    if (excluded && idx < 0) {
      next.push(did);
    }
    if (!excluded && idx >= 0) {
      next.splice(idx, 1);
    }
    this.infoExcludedDevices = next;
    AppSettingsStore.setStringArray('infoExcludedDevices', next);
  }

  private selectAllHomesFromSheet(): void {
    this.selectedHomeId = ALL_HOMES_ID;
    this.selectedHomeName = ALL_HOMES_NAME;
    AppSettingsStore.setString('selectedHomeId', ALL_HOMES_ID);
    AppSettingsStore.setString('selectedHomeName', ALL_HOMES_NAME);
    this.homeSelectionVersion = this.homeSelectionVersion + 1;
    this.showFamilySheet = false;
  }

  private selectHomeFromSheet(home: XiaomiHome): void {
    this.selectedHomeId = home.homeId;
    this.selectedHomeName = home.name;
    AppSettingsStore.setString('selectedHomeId', home.homeId);
    AppSettingsStore.setString('selectedHomeName', home.name);
    this.homeSelectionVersion = this.homeSelectionVersion + 1;
    this.showFamilySheet = false;
  }

  private refreshInfoOnEnter(): void {
    const now = Date.now();
    if (now - this.lastInfoRefreshAt < 1000) {
      return;
    }
    this.lastInfoRefreshAt = now;
    this.loadInfoData(true);
  }

  private startInfoRefreshTimer(): void {
    this.stopInfoRefreshTimer();
    const seconds = this.infoRefreshIntervalSeconds();
    this.infoRefreshTimer = setInterval(() => {
      if (this.activeTab === this.infoTabIndex()) {
        this.refreshInfoOnEnter();
      }
    }, seconds * 1000);
  }

  private stopInfoRefreshTimer(): void {
    if (this.infoRefreshTimer >= 0) {
      clearInterval(this.infoRefreshTimer);
      this.infoRefreshTimer = -1;
    }
  }

  private infoRefreshIntervalSeconds(): number {
    const value = Number(this.infoRefreshInterval);
    return Number.isNaN(value) || value <= 0 ? 30 : value;
  }

  /** 消息、信息、我的三个标签页的顶部留白 */
  private topOffset(): number {
    return (this.isWearable ? 64 : CONTENT_TOP_OFFSET) + this.statusBarHeight;
  }

  /** 首页的顶部留白：首页的标题栏比其他页面矮，留白相应减小 */
  private homeTopOffset(): number {
    return (this.isWearable ? 64 : HOME_TOP_OFFSET) + this.statusBarHeight;
  }

  private contentPadding(): number {
    return this.isWearable ? 12 : 20;
  }

  private cardPadding(): number {
    return this.isWearable ? 10 : HwSpace.md;
  }

  onInfoRefreshIntervalChanged(): void {
    if (this.activeTab === this.infoTabIndex()) {
      this.startInfoRefreshTimer();
    }
  }

  onTemperatureUnitChanged(): void {
    if (this.activeTab === this.infoTabIndex()) {
      this.loadInfoData(true);
    }
  }

  deviceLocation(device: XiaomiDevice): string {
    if (this.selectedHomeId === ALL_HOMES_ID) {
      const homeTitle = this.homeTitleForDevice(device);
      const localTitle = this.localRoomTitleForDevice(device);
      if (localTitle.length > 0) {
        return `${homeTitle} · ${localTitle}`;
      }
      if (device.roomName.length > 0) {
        return `${homeTitle} · ${device.roomName}`;
      }
      return homeTitle;
    }
    const localTitle = this.localRoomTitleForDevice(device);
    if (localTitle.length > 0) {
      return localTitle;
    }
    return device.roomName;
  }

  private homeTitleForDevice(device: XiaomiDevice): string {
    const homeName = device.homeName;
    if (homeName.length === 0) {
      return '我的家';
    }
    if (homeName.endsWith('家')) {
      return homeName;
    }
    return `${homeName}的家`;
  }

  private localRoomTitleForDevice(device: XiaomiDevice): string {
    for (let i = 0; i < this.localRooms.length; i++) {
      const room = this.localRooms[i];
      if (room.dids.indexOf(device.did) >= 0) {
        return `${room.floor}楼 ${room.name}`;
      }
    }
    return '';
  }

  private sortVisibleDevices(devices: XiaomiDevice[]): XiaomiDevice[] {
    // 收藏（置顶）优先级高于排序模式：无论怎么排，置顶设备都在最前面
    const favorites: XiaomiDevice[] = [];
    const others: XiaomiDevice[] = [];
    for (let i = 0; i < devices.length; i++) {
      if (this.isFavoriteDevice(devices[i].did)) {
        favorites.push(devices[i]);
      } else {
        others.push(devices[i]);
      }
    }
    const result: XiaomiDevice[] = this.applyDeviceBaseSort(favorites);
    const rest = this.applyDeviceBaseSort(others);
    for (let k = 0; k < rest.length; k++) {
      result.push(rest[k]);
    }
    return result;
  }

  /** 收藏组内 / 非收藏组内各自应用的基准排序（在线优先 / 按名称 / 按房间分组） */
  private applyDeviceBaseSort(devices: XiaomiDevice[]): XiaomiDevice[] {
    const working = devices.slice();
    if (this.deviceSortMode === 'name') {
      working.sort((a: XiaomiDevice, b: XiaomiDevice): number => {
        return this.homeDisplayName(a).localeCompare(this.homeDisplayName(b), 'zh-CN');
      });
      return working;
    }
    const byOnlineDesc = (a: XiaomiDevice, b: XiaomiDevice): number => {
      const aOnline = a.online ? 1 : 0;
      const bOnline = b.online ? 1 : 0;
      return bOnline - aOnline;
    };
    if (this.deviceSortMode !== 'room') {
      working.sort(byOnlineDesc);
      return working;
    }
    const result: XiaomiDevice[] = [];
    const added = new Set<string>();
    for (let i = 0; i < this.localRooms.length; i++) {
      const room = this.localRooms[i];
      const roomDevices: XiaomiDevice[] = [];
      for (let j = 0; j < room.dids.length; j++) {
        const did = room.dids[j];
        if (added.has(did)) {
          continue;
        }
        const matched = this.findDeviceByDid(working, did);
        if (matched !== null) {
          roomDevices.push(matched);
          added.add(did);
        }
      }
      roomDevices.sort(byOnlineDesc);
      for (let k = 0; k < roomDevices.length; k++) {
        result.push(roomDevices[k]);
      }
    }
    const rest: XiaomiDevice[] = [];
    for (let i = 0; i < working.length; i++) {
      if (!added.has(working[i].did)) {
        rest.push(working[i]);
      }
    }
    rest.sort(byOnlineDesc);
    for (let k = 0; k < rest.length; k++) {
      result.push(rest[k]);
    }
    return result;
  }

  private findDeviceByDid(devices: XiaomiDevice[], did: string): XiaomiDevice | null {
    for (let i = 0; i < devices.length; i++) {
      if (devices[i].did === did) {
        return devices[i];
      }
    }
    return null;
  }

  /** 同步本地设备覆盖数据（改名 / 收藏 / 排序模式），从详情页或设置页返回后保持一致 */
  private loadDeviceOverrides(): void {
    this.favoriteDevices = DeviceOverrideStore.loadFavorites();
    this.nameOverrides = DeviceOverrideStore.loadNameOverrides();
    const storedMode = AppSettingsStore.getString(DEVICE_SORT_MODE_KEY, '');
    if (storedMode === 'smart' || storedMode === 'name' || storedMode === 'room') {
      this.deviceSortMode = storedMode;
    } else {
      this.deviceSortMode = this.sortDevicesByRoom ? 'room' : 'smart';
    }
  }

  /**
   * 设备显示名：本地改名覆盖优先，其次云端名称。
   * 走内存副本而不是每次读盘，避免列表每帧都做一次 JSON 解析。
   */
  private homeDisplayName(device: XiaomiDevice): string {
    const override = this.nameOverrides[device.did];
    if (override !== undefined && override.length > 0) {
      return override;
    }
    return device.name;
  }

  /** 供卡片标识等只需要 did + 云端名的场景使用，统一走 DeviceOverrideStore 口径 */
  private displayNameForDid(did: string, cloudName: string): string {
    return DeviceOverrideStore.getDisplayName(did, cloudName);
  }

  private isFavoriteDevice(did: string): boolean {
    return this.favoriteDevices.indexOf(did) >= 0;
  }

  /**
   * 置顶管理页的列表。
   * 只从当前家庭已展示的设备里取，已下架/已本地移除的 did 不再出现，
   * 但也不会被自动清掉（换回家后置顶关系仍在）。
   */
  private favoriteDeviceList(): XiaomiDevice[] {
    const result: XiaomiDevice[] = [];
    for (let i = 0; i < this.favoriteDevices.length; i++) {
      const matched = this.findDeviceByDid(this.devices, this.favoriteDevices[i]);
      if (matched !== null) {
        result.push(matched);
      }
    }
    return result;
  }

  private setDeviceSortMode(mode: string): void {
    this.deviceSortMode = mode;
    AppSettingsStore.setString(DEVICE_SORT_MODE_KEY, mode);
    // 设置页的「按房间排序」开关与这里的 room 模式是同一个语义，双向同步避免两处显示不一致
    const roomFlag = mode === 'room';
    if (this.sortDevicesByRoom !== roomFlag) {
      AppSettingsStore.setBoolean('sortDevicesByRoom', roomFlag);
      this.sortDevicesByRoom = roomFlag;
    }
    FeedbackLogService.recordOperation('UI', `切换设备排序为 ${mode}`);
    this.applyDeviceVisibility();
  }

  private deviceSortLabel(): string {
    if (this.deviceSortMode === 'name') {
      return '按名称';
    }
    if (this.deviceSortMode === 'room') {
      return '按房间分组';
    }
    return '在线优先';
  }

  /** 排序模式菜单：用符号打勾而不是改文案，避免菜单宽度随选中项跳动 */
  /** 打开排序方式选择面板 */
  private openSortSheet(): void {
    this.showSortSheet = true;
  }


  private toggleDeviceFavorite(did: string): void {
    const favorite = DeviceOverrideStore.toggleFavorite(did);
    this.favoriteDevices = DeviceOverrideStore.loadFavorites();
    this.applyDeviceVisibility();
    this.getUIContext().getPromptAction().showToast({
      message: favorite ? '已置顶，设备排在列表最前' : '已取消置顶'
    });
  }

  private openRenameSheet(did: string): void {
    this.renameDid = did;
    let current = '';
    for (let i = 0; i < this.allVisibleDevices.length; i++) {
      if (this.allVisibleDevices[i].did === did) {
        current = this.homeDisplayName(this.allVisibleDevices[i]);
        break;
      }
    }
    this.renameValue = current;
    this.showRenameSheet = true;
  }

  private saveDeviceRename(): void {
    const did = this.renameDid;
    if (did.length === 0) {
      this.showRenameSheet = false;
      return;
    }
    const trimmed = this.renameValue.trim();
    if (trimmed.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '设备名称不能为空' });
      return;
    }
    DeviceOverrideStore.setNameOverride(did, trimmed);
    this.nameOverrides = DeviceOverrideStore.loadNameOverrides();
    this.showRenameSheet = false;
    this.applyDeviceVisibility();
    this.getUIContext().getPromptAction().showToast({ message: '已重命名' });
  }

  /** 恢复云端名称：清空覆盖值即可（DeviceOverrideStore 对空字符串就是删除语义） */
  private resetDeviceRename(): void {
    if (this.renameDid.length === 0) {
      return;
    }
    DeviceOverrideStore.setNameOverride(this.renameDid, '');
    this.nameOverrides = DeviceOverrideStore.loadNameOverrides();
    this.showRenameSheet = false;
    this.applyDeviceVisibility();
    this.getUIContext().getPromptAction().showToast({ message: '已恢复为云端名称' });
  }

  // ==================== 房间分组 chips ====================

  private currentHome(): XiaomiHome | null {
    for (let i = 0; i < this.homes.length; i++) {
      if (this.homes[i].homeId === this.selectedHomeId) {
        return this.homes[i];
      }
    }
    return null;
  }

  private findRoomChip(key: string): RoomChip | null {
    for (let i = 0; i < this.roomChips.length; i++) {
      if (this.roomChips[i].key === key) {
        return this.roomChips[i];
      }
    }
    return null;
  }

  private deviceMatchesCandidate(device: XiaomiDevice, candidate: RoomCandidate): boolean {
    if (candidate.roomId.length > 0 && device.roomId === candidate.roomId) {
      return true;
    }
    if (candidate.name.length > 0 && device.roomName === candidate.name) {
      return true;
    }
    return candidate.dids.indexOf(device.did) >= 0;
  }

  /**
   * 重建房间 chip。
   *
   * 房间来源三份，按优先级依次占用设备，避免同一台设备被两个 chip 同时统计：
   *   1. 云端家庭房间（home.roomList）；
   *   2. 本地房间（RoomStore 里用户自己划的楼层/房间，只取当前家庭的）；
   *   3. 设备自带 roomName（云端没建房间时的兜底）。
   * 都没命中的设备归到「未分类」。
   */
  private rebuildRoomChips(): void {
    const source = this.allVisibleDevices;
    const chips: RoomChip[] = [];
    chips.push({
      key: ROOM_ALL_KEY,
      name: '全部',
      roomId: '',
      dids: [],
      count: source.length
    });

    const candidates: RoomCandidate[] = [];
    const knownNames = new Set<string>();
    const home = this.currentHome();
    if (home !== null) {
      for (let i = 0; i < home.roomList.length; i++) {
        const room = home.roomList[i];
        if (knownNames.has(room.name)) {
          continue;
        }
        knownNames.add(room.name);
        candidates.push({
          key: `room_${room.roomId}`,
          name: room.name,
          roomId: room.roomId,
          dids: room.dids.slice()
        });
      }
    }
    for (let i = 0; i < this.localRooms.length; i++) {
      const localRoom = this.localRooms[i];
      const displayName = localRoom.floor.length > 0 ? `${localRoom.floor}楼 ${localRoom.name}` : localRoom.name;
      if (displayName.length === 0 || knownNames.has(displayName)) {
        continue;
      }
      knownNames.add(displayName);
      candidates.push({
        key: `local_${localRoom.id}`,
        name: displayName,
        roomId: '',
        dids: localRoom.dids.slice()
      });
    }
    for (let i = 0; i < source.length; i++) {
      const name = source[i].roomName.trim();
      if (name.length === 0 || knownNames.has(name)) {
        continue;
      }
      knownNames.add(name);
      candidates.push({
        key: `name_${name}`,
        name: name,
        roomId: '',
        dids: []
      });
    }

    const consumed = new Set<string>();
    for (let i = 0; i < candidates.length; i++) {
      const candidate = candidates[i];
      const dids: string[] = [];
      for (let j = 0; j < source.length; j++) {
        const device = source[j];
        if (consumed.has(device.did)) {
          continue;
        }
        if (!this.deviceMatchesCandidate(device, candidate)) {
          continue;
        }
        dids.push(device.did);
        consumed.add(device.did);
      }
      if (dids.length > 0) {
        chips.push({
          key: candidate.key,
          name: candidate.name,
          roomId: candidate.roomId,
          dids: dids,
          count: dids.length
        });
      }
    }

    const unroomed: string[] = [];
    for (let i = 0; i < source.length; i++) {
      if (!consumed.has(source[i].did)) {
        unroomed.push(source[i].did);
      }
    }
    if (unroomed.length > 0) {
      chips.push({
        key: ROOM_UNROOMED_KEY,
        name: '未分类',
        roomId: '',
        dids: unroomed,
        count: unroomed.length
      });
    }
    this.roomChips = chips;
  }

  /** 房间筛选 + 关键词检索：结果写进 filteredDevices，列表只渲染它 */
  private updateFilteredDevices(): void {
    const keyword = this.searchKeyword.trim().toLowerCase();
    let base: XiaomiDevice[] = this.devices;
    if (this.selectedRoomKey !== ROOM_ALL_KEY) {
      const chip = this.findRoomChip(this.selectedRoomKey);
      if (chip !== null) {
        const roomFiltered: XiaomiDevice[] = [];
        for (let i = 0; i < this.devices.length; i++) {
          if (chip.dids.indexOf(this.devices[i].did) >= 0) {
            roomFiltered.push(this.devices[i]);
          }
        }
        base = roomFiltered;
      }
    }
    if (keyword.length === 0) {
      this.filteredDevices = base;
      return;
    }
    const next: XiaomiDevice[] = [];
    for (let i = 0; i < base.length; i++) {
      const device = base[i];
      const displayName = this.homeDisplayName(device);
      const roomName = this.deviceLocation(device);
      if (displayName.toLowerCase().includes(keyword) ||
        device.name.toLowerCase().includes(keyword) ||
        device.model.toLowerCase().includes(keyword) ||
        roomName.toLowerCase().includes(keyword)) {
        next.push(device);
      }
    }
    this.filteredDevices = next;
  }

  private selectRoom(key: string): void {
    if (this.selectedRoomKey === key) {
      return;
    }
    this.selectedRoomKey = key;
    FeedbackLogService.recordOperation('UI', `切换房间筛选 ${key}`);
    this.updateFilteredDevices();
  }

  private clearSearch(): void {
    this.searchKeyword = '';
    this.updateFilteredDevices();
  }

  /** 空列表原因文案：区分「搜不到」「房间是空的」「这个家没设备」 */
  private emptyDeviceHint(): string {
    if (this.searchKeyword.trim().length > 0) {
      // 带上关键词，便于确认过滤确实生效（而不是输入没进来）
      return `没有匹配「${this.searchKeyword.trim()}」的设备，换个关键词试试`;
    }
    if (this.selectedRoomKey === ROOM_ALL_KEY) {
      return '当前家庭没有设备';
    }
    return '该房间暂无设备';
  }

  // ==================== 快捷开关 ====================

  private hasQuickSwitch(device: XiaomiDevice): boolean {
    const target = this.quickPowerTargets.get(device.did);
    return target !== undefined && target.used;
  }

  private isQuickPowerOn(device: XiaomiDevice): boolean {
    return this.quickPowerStates[device.did] === true;
  }

  /**
   * 在 spec 中查找可写布尔型电源属性。
   * 只要 power/switch/开关 关键字且可写，比设备详情页的属性猜测宽松，
   * 因为首页开关出错的代价是误操作，宁可不显示也不猜错 → 这里仍要求 writable 且 bool。
   */
  private findPowerProperty(spec: MIoTSpecInstance): QuickPowerTarget | null {
    for (let i = 0; i < spec.services.length; i++) {
      const service = spec.services[i];
      for (let j = 0; j < service.properties.length; j++) {
        const prop = service.properties[j];
        if (!prop.writable || prop.format.toLowerCase() !== 'bool') {
          continue;
        }
        const text = `${prop.name} ${prop.description} ${prop.type}`.toLowerCase();
        if (text.includes('power') || text.includes('switch') || text.includes('开关')) {
          return { siid: service.iid, piid: prop.iid, used: true };
        }
      }
    }
    return null;
  }

  /** 恢复持久化的电源属性与开关状态，冷启动时按钮立刻可见、颜色为上次已知状态 */
  private loadPersistedQuickPower(): void {
    try {
      const propsRaw = AppSettingsStore.getString(QUICK_POWER_PROPS_KEY, '');
      if (propsRaw.length > 0) {
        const props = JSON.parse(propsRaw) as Record<string, QuickPowerTarget>;
        const propDids = Object.keys(props);
        for (let i = 0; i < propDids.length; i++) {
          this.quickPowerTargets.set(propDids[i], props[propDids[i]]);
        }
      }
      const statesRaw = AppSettingsStore.getString(QUICK_POWER_STATES_KEY, '');
      if (statesRaw.length > 0) {
        this.quickPowerStates = JSON.parse(statesRaw) as Record<string, boolean>;
      }
      this.quickPowerVersion++;
    } catch (err) {
      // 持久化数据损坏时忽略，等联网重新解析
      Logger.warn('restore quick power cache failed, %{public}s',
        err instanceof Error ? err.message : String(err));
    }
  }

  private persistQuickPowerTargets(): void {
    const payload: Record<string, QuickPowerTarget> = {};
    this.quickPowerTargets.forEach((value: QuickPowerTarget, did: string) => {
      payload[did] = value;
    });
    AppSettingsStore.setString(QUICK_POWER_PROPS_KEY, JSON.stringify(payload));
  }

  private persistQuickPowerStates(): void {
    AppSettingsStore.setString(QUICK_POWER_STATES_KEY, JSON.stringify(this.quickPowerStates));
  }

  private copyQuickPowerStates(): Record<string, boolean> {
    const copy: Record<string, boolean> = {};
    const copyDids = Object.keys(this.quickPowerStates);
    for (let i = 0; i < copyDids.length; i++) {
      copy[copyDids[i]] = this.quickPowerStates[copyDids[i]];
    }
    return copy;
  }

  /** 并行解析每台在线设备的电源属性并读取当前开关状态 */
  async loadQuickSwitchStates(): Promise<void> {
    if (!this.pageAlive) {
      return;
    }
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < this.allVisibleDevices.length; i++) {
      const device = this.allVisibleDevices[i];
      if (!device.online) {
        continue;
      }
      tasks.push(this.loadQuickSwitchForDevice(device));
    }
    try {
      await Promise.all(tasks);
    } catch (err) {
      // 单设备失败不应影响其它设备
      Logger.warn('load quick switch states failed, %{public}s',
        err instanceof Error ? err.message : String(err));
    }
    if (!this.pageAlive) {
      return;
    }
    this.persistQuickPowerTargets();
    // 电源属性都解析完了，把可以开关的设备清单发布给多设备卡片
    this.publishCardDevices();
    // 开关状态刚读过一轮：发布给桌面卡片，让卡片与应用显示一致（包括上一次刷新失败的卡片）
    this.publishCardStates(true);
  }

  private async loadQuickSwitchForDevice(device: XiaomiDevice): Promise<void> {
    if (!this.pageAlive) {
      return;
    }
    let target = this.quickPowerTargets.get(device.did);
    if (target === undefined) {
      // 路由器不支持控制，直接不查 spec，省一次网络请求
      if (this.isRouterDevice(device)) {
        return;
      }
      try {
        const context = getContext(this) as common.UIAbilityContext;
        const spec = await xiaomiDataService.getDeviceSpecForDeviceCached(device, context);
        const found = this.findPowerProperty(spec);
        if (!this.pageAlive) {
          return;
        }
        // 没有电源属性（传感器/网关/红外虚拟设备等）标记为不可开关，之后不再重试
        target = found === null ? { siid: -1, piid: -1, used: false } : found;
        this.quickPowerTargets.set(device.did, target);
        // 属性表是普通 Map，改它不会触发重绘，用版本号踢一次条件求值
        this.quickPowerVersion++;
        if (!target.used) {
          return;
        }
      } catch (err) {
        // spec 拉取失败，下次进首页再试
        return;
      }
    }
    if (!target.used) {
      return;
    }
    await this.refreshQuickSwitchState(device, target);
  }

  private async refreshQuickSwitchState(device: XiaomiDevice, target: QuickPowerTarget): Promise<void> {
    try {
      const controller = await xiaomiDataService.getDeviceController(device);
      const results = await controller.getProperties(device.did, [
        { did: device.did, siid: target.siid, piid: target.piid }
      ]);
      if (results.length > 0 && this.pageAlive) {
        const next: Record<string, boolean> = this.copyQuickPowerStates();
        next[device.did] = results[0].value === true;
        this.quickPowerStates = next;
        this.persistQuickPowerStates();
        this.quickPowerReadAt.set(device.did, Date.now());
      }
    } catch (err) {
      // 读取失败保持未知态（灰灯），不打断列表
    }
  }

  /** 乐观切换：先改本地状态让按钮立刻响应，写失败再回滚 */
  async toggleQuickSwitch(device: XiaomiDevice): Promise<void> {
    const target = this.quickPowerTargets.get(device.did);
    if (target === undefined || !target.used) {
      return;
    }
    const current = this.quickPowerStates[device.did] === true;
    const optimistic: Record<string, boolean> = this.copyQuickPowerStates();
    optimistic[device.did] = !current;
    this.quickPowerStates = optimistic;
    this.quickPowerReadAt.set(device.did, Date.now());
    FeedbackLogService.recordOperation('UI',
      `快捷开关 ${this.homeDisplayName(device)} → ${!current ? '开' : '关'}`);
    // 把切换后的状态立即发给桌面卡片，不必等到下一次刷新
    this.publishCardStates(false);
    try {
      const controller = await xiaomiDataService.getDeviceController(device);
      await controller.setProperty(device.did, target.siid, target.piid, !current);
    } catch (err) {
      if (!this.pageAlive) {
        return;
      }
      const rollback: Record<string, boolean> = this.copyQuickPowerStates();
      rollback[device.did] = current;
      this.quickPowerStates = rollback;
      // 没有切换成功：这台设备的状态要重新确认，卡片会改为联网读取
      this.quickPowerReadAt.delete(device.did);
      this.publishCardStates(false);
      this.getUIContext().getPromptAction().showToast({ message: '控制失败，请重试' });
    }
  }

  // ==================== 全部开关 ====================

  /** 当前列表中带快捷电源开关、且已经读到开关状态的设备 */
  private switchableDevices(): XiaomiDevice[] {
    const list: XiaomiDevice[] = [];
    for (let i = 0; i < this.filteredDevices.length; i++) {
      const device = this.filteredDevices[i];
      // quickPowerVersion 作为渲染依赖：电源属性解析完成后这里会重新求值
      if (this.quickPowerVersion >= 0 && this.hasQuickSwitch(device) && this.isQuickPowerStateKnown(device)) {
        list.push(device);
      }
    }
    return list;
  }

  private switchedOnCount(devices: XiaomiDevice[]): number {
    let count = 0;
    for (let i = 0; i < devices.length; i++) {
      if (this.isQuickPowerOn(devices[i])) {
        count++;
      }
    }
    return count;
  }

  /** 「设备」标题旁的数量说明，例如「3 台开启 / 共 6 台」 */
  private deviceCountSummary(): string {
    const on = this.switchedOnCount(this.switchableDevices());
    return `${on} 台开启 / 共 ${this.filteredDevices.length} 台`;
  }

  /**
   * 全部开关的状态。
   *
   * 只统计已读到开关状态的设备：全部开启为 on，全部关闭为 off，
   * 只有其中一部分开启为 mixed（部分开启）。
   */
  private masterSwitchState(): string {
    const devices = this.switchableDevices();
    const on = this.switchedOnCount(devices);
    if (on === 0) {
      return 'off';
    }
    return on === devices.length ? 'on' : 'mixed';
  }

  /**
   * 一键开启 / 关闭当前列表里的全部可开关设备。
   *
   * 先把界面改成目标状态（乐观更新），再逐台下发；哪一台失败就把哪一台改回去，
   * 最后用提示汇报失败数量。离线或没有电源属性的设备不在范围内。
   */
  async toggleAllDevices(on: boolean): Promise<void> {
    if (this.allSwitchBusy) {
      return;
    }
    const targets: XiaomiDevice[] = [];
    const switchable = this.switchableDevices();
    for (let i = 0; i < switchable.length; i++) {
      if (this.isQuickPowerOn(switchable[i]) !== on) {
        targets.push(switchable[i]);
      }
    }
    if (targets.length === 0) {
      return;
    }
    this.allSwitchBusy = true;
    FeedbackLogService.recordOperation('UI', `全部开关 → ${on ? '开' : '关'}，共 ${targets.length} 台`);
    const optimistic = this.copyQuickPowerStates();
    for (let i = 0; i < targets.length; i++) {
      optimistic[targets[i].did] = on;
    }
    this.quickPowerStates = optimistic;
    this.persistQuickPowerStates();
    for (let i = 0; i < targets.length; i++) {
      this.quickPowerReadAt.set(targets[i].did, Date.now());
    }
    // 把切换后的状态立即发给桌面卡片
    this.publishCardStates(false);
    let failed = 0;
    for (let i = 0; i < targets.length; i++) {
      const device = targets[i];
      const target = this.quickPowerTargets.get(device.did);
      if (target === undefined || !target.used) {
        failed++;
        continue;
      }
      try {
        const controller = await xiaomiDataService.getDeviceController(device);
        await controller.setProperty(device.did, target.siid, target.piid, on);
      } catch (err) {
        failed++;
        Logger.error('toggle all devices failed, %{public}s',
          err instanceof Error ? err.message : String(err));
        if (this.pageAlive) {
          const rollback = this.copyQuickPowerStates();
          rollback[device.did] = !on;
          this.quickPowerStates = rollback;
          this.persistQuickPowerStates();
          // 没有切换成功：这台设备的状态要重新确认，卡片会改为联网读取
          this.quickPowerReadAt.delete(device.did);
          this.publishCardStates(false);
        }
      }
    }
    this.allSwitchBusy = false;
    if (!this.pageAlive) {
      return;
    }
    const action = on ? '开启' : '关闭';
    this.getUIContext().getPromptAction().showToast({
      message: failed === 0 ? `已${action} ${targets.length} 台设备`
        : `已${action} ${targets.length - failed} 台，${failed} 台失败`
    });
  }

  // ==================== 下拉刷新 / 通知直达 ====================

  private refreshStateText(state: RefreshStatus): string {
    if (state === RefreshStatus.OverDrag) {
      return '释放立即刷新';
    }
    if (state === RefreshStatus.Refresh) {
      return '正在刷新…';
    }
    if (state === RefreshStatus.Done) {
      return '刷新完成';
    }
    return '下拉刷新';
  }

  /** 首页下拉：设备列表与信息页概览一起刷新，避免两块数据不同步 */
  private handleHomePullRefresh(): void {
    this.homeRefreshing = true;
    this.loadDeviceOverrides();
    this.loadData(true, true)
      .then((): Promise<void> => this.loadInfoData(true))
      .catch((err: Error) => {
        Logger.error('pull refresh failed, %{public}s', err.message);
      })
      .finally(() => {
        this.homeRefreshing = false;
      });
  }

  onPendingDeviceDidChanged(): void {
    this.consumePendingDeviceDetail();
  }

  onPendingQuickCardChanged(): void {
    this.consumePendingQuickCard();
  }

  /**
   * 消费「从桌面卡片点入」的标记：打开桌面卡片的设备选择面板，并清空标记。
   *
   * 编号为 unknown 表示这张卡片还没有拿到自己的编号（卡片数据仍是旧格式），
   * 这时按「为接下来添加的卡片选择设备」处理：选定设备后已有的未绑定卡片会自动用上它。
   */
  private consumePendingQuickCard(): void {
    const formId = this.pendingQuickCardFormId;
    if (formId === undefined || formId.length === 0) {
      return;
    }
    AppStorage.setOrCreate('pendingQuickCardFormId', '');
    if (formId === 'info') {
      // 环境卡被点按：切换到「信息」页并刷新数据
      this.activeTab = this.infoTabIndex();
      this.refreshInfoOnEnter();
      this.startInfoRefreshTimer();
      return;
    }
    const reportedKind = this.pendingQuickCardKind;
    AppStorage.setOrCreate('pendingQuickCardKind', '');
    this.openQuickCardPickerFor(formId === 'unknown' ? '' : formId, reportedKind);
  }

  /**
   * 为一张已经在桌面上的卡片打开设备选择面板。
   *
   * 卡片的记录由卡片服务保存，它与应用可能不在同一个进程：先重新读取设置文件，
   * 才能看到这张卡片的类型和它已经选过的设备。
   *
   * @param reportedKind 卡片页面点按时报告的自己属于哪一种类型；为空表示卡片没有报告
   */
  private async openQuickCardPickerFor(formId: string, reportedKind: string): Promise<void> {
    if (formId.length > 0) {
      try {
        await AppSettingsStore.reloadFromDisk(getContext(this) as common.UIAbilityContext);
        AppSettingsStore.init(getContext(this) as common.UIAbilityContext);
      } catch (err) {
        Logger.warn('reload settings before card picker failed, %{public}s',
          err instanceof Error ? err.message : String(err));
      }
      if (!this.pageAlive) {
        return;
      }
      this.ensureQuickCardBinding(formId, reportedKind);
      const binding = QuickCardStore.bindingFor(formId);
      Logger.info(`card picker: card ${formId.slice(-4)} kind=${binding === null ? 'none' : binding.kind}` +
        `, reported=${reportedKind.length > 0 ? reportedKind : 'none'}`);
    }
    this.openQuickCardPicker(formId);
  }

  /**
   * 核对一张桌面卡片的记录，需要时把它补上或改正。
   *
   * 记录本来由卡片服务在添加卡片时保存。多设备卡片被点按时会报告自己的类型（reportedKind）：
   * 记录丢失时按这个类型重建；记录的类型与它不一致时（例如记录被覆盖之后，
   * 这张卡片被当成单台设备的卡片保存过），按正确的类型重新保存。
   */
  private ensureQuickCardBinding(formId: string, reportedKind: string): void {
    if (reportedKind.length === 0) {
      return;
    }
    const binding = QuickCardStore.bindingFor(formId);
    if (binding !== null && binding.kind === reportedKind) {
      return;
    }
    const fixed = new QuickCardBinding();
    fixed.kind = reportedKind;
    QuickCardStore.bind(formId, fixed);
  }

  /** 消费通知深链的待处理设备 did：跳详情并清空标记，否则返回首页会反复弹详情 */
  private consumePendingDeviceDetail(): void {
    const did = this.pendingDeviceDetailDid;
    if (did === undefined || did.length === 0) {
      return;
    }
    AppStorage.setOrCreate('pendingDeviceDetailDid', '');
    const target = this.findDeviceByDid(this.allVisibleDevices, did);
    // 路由器详情会先弹风险提示，由用户在提示里决定是否继续
    if (target !== null && this.isRouterDevice(target)) {
      this.showRouterWarningDialog(did);
      return;
    }
    this.pageInfos.pushPathByName('deviceDetail', new DeviceDetailRouteParam(did));
  }

  pageTitle(): string {
    if (this.activeTab === 0) {
      return this.selectedHomeName.length > 0 ? this.selectedHomeName : '我的家庭';
    }
    if (this.isWearable) {
      return '我的';
    }
    if (this.activeTab === this.messagesTabIndex()) {
      return '家庭消息';
    }
    if (this.activeTab === this.infoTabIndex()) {
      return '信息';
    }
    return '我的';
  }

  /** 消息 Tab 下标：手机/平板为 1，穿戴同为 1 */
  private messagesTabIndex(): number {
    return 1;
  }

  /** 信息 Tab 下标：手机/平板为 2；穿戴设备没有信息页，返回 -1 */
  private infoTabIndex(): number {
    return this.isWearable ? -1 : 2;
  }

  onBreakpointChange(): void {
    const wideBp: boolean = this.widthBp === WidthBreakpoint.WIDTH_LG ||
      this.widthBp === WidthBreakpoint.WIDTH_XL;
    const wide: boolean = wideBp && this.pcLayoutEnabled;
    if (wide !== this.isWideScreen) {
      this.isWideScreen = wide;
      if (wide) {
        this.sideBarWidth = SIDE_BAR_WIDTH_DEFAULT;
      }
    }
  }

  // ==================== 家庭消息（云端告警）====================

  /**
   * 拉取当前家庭的消息列表。
   *
   * 消息是家庭级接口，失败不影响主流程，因此单独异步拉、静默失败。
   * 已读状态由 MessageReadStore 持久化，换设备/重启后仍能区分未读。
   */
  private async loadCloudMessages(): Promise<void> {
    if (this.messageLoading) {
      return;
    }
    // 游客态没有账号，消息接口必然失败；静默留空即可
    if (this.guestMode) {
      this.cloudMessages = [];
      return;
    }
    if (this.selectedHomeId.length === 0 || this.selectedHomeId === ALL_HOMES_ID) {
      // 未选家庭 / 全部家庭时不查询：消息接口必须带具体 homeId
      this.cloudMessages = [];
      return;
    }
    this.messageLoading = true;
    try {
      const list = await xiaomiDataService.getCloudMessageList(this.selectedHomeId);
      if (this.pageAlive) {
        this.cloudMessages = list;
        this.messageLoadFailed = false;
      }
    } catch (err) {
      // 消息拉取失败不打扰用户：保留上一次结果，并在没有可显示的消息时说明读取失败
      this.messageLoadFailed = true;
      Logger.error('load cloud messages failed, %{public}s', err instanceof Error ? err.message : String(err));
    } finally {
      this.messageLoading = false;
    }
  }

  /** 首页预览用的最近消息：完整列表在独立消息页 */
  private recentMessages(): MijiaMessageItem[] {
    if (this.cloudMessages.length <= 3) {
      return this.cloudMessages;
    }
    return this.cloudMessages.slice(0, 3);
  }

  private isMessageUnread(item: MijiaMessageItem): boolean {
    return this.readMessageIds.indexOf(item.messageId) < 0;
  }

  private unreadMessageCount(): number {
    let count = 0;
    for (let i = 0; i < this.cloudMessages.length; i++) {
      if (this.isMessageUnread(this.cloudMessages[i])) {
        count++;
      }
    }
    return count;
  }

  private markMessageRead(item: MijiaMessageItem): void {
    MessageReadStore.markRead(item.messageId);
    this.readMessageIds = MessageReadStore.loadReadIds();
  }

  private markAllMessagesRead(): void {
    const ids: string[] = [];
    for (let i = 0; i < this.cloudMessages.length; i++) {
      ids.push(this.cloudMessages[i].messageId);
    }
    MessageReadStore.markAllRead(ids);
    this.readMessageIds = MessageReadStore.loadReadIds();
  }

  private formatMessageTime(seconds: number): string {
    if (!Number.isFinite(seconds) || seconds <= 0) {
      return '';
    }
    const date = new Date(seconds * 1000);
    const month = date.getMonth() + 1;
    const day = date.getDate();
    const hour = date.getHours();
    const minute = date.getMinutes();
    const pad = (v: number): string => (v < 10 ? `0${v}` : `${v}`);
    return `${month}/${day} ${pad(hour)}:${pad(minute)}`;
  }

  private refreshCurrentTab(): void {
    if (this.isWearable && this.activeTab === this.tabMineIndex()) {
      this.loadData(true, true);
      this.loadAccount();
      return;
    }
    if (this.activeTab === this.messagesTabIndex()) {
      this.loadCloudMessages();
    } else if (this.activeTab === this.infoTabIndex()) {
      this.loadInfoData(false);
    } else if (this.activeTab === this.tabMineIndex()) {
      this.loadData(true, true);
      this.loadAccount();
    } else {
      this.loadData(true);
    }
  }

  /**
   * 底部 Tab 顺序：首页 / 消息 / 信息 / 我的。
   * 穿戴设备没有信息页，顺序为 首页 / 消息 / 我的。
   */
  private tabLabel(index: number): string {
    if (index === 0) {
      return '首页';
    }
    if (index === 1) {
      return '消息';
    }
    if (index === 2) {
      return this.isWearable ? '我的' : '信息';
    }
    return '我的';
  }

  @Builder
  tabIcon(index: number) {
    if (index === 0) {
      SymbolGlyph(this.activeTab === 0 ? $r('sys.symbol.house_fill') : $r('sys.symbol.house'))
        .fontSize(24)
        .fontColor([this.activeTab === 0 ? HwColor.primary : HwColor.textSecondary])
    } else if (index === 1) {
      // 消息：有未读时用实心铃铛提示
      // 消息用信封（工程内已确认存在的符号）；有未读时改用实心标记
      SymbolGlyph(this.unreadMessageCount() > 0
        ? $r('sys.symbol.envelope_fill') : $r('sys.symbol.envelope'))
        .fontSize(24)
        .fontColor([this.activeTab === this.messagesTabIndex() || this.unreadMessageCount() > 0
          ? this.accent() : HwColor.textSecondary])
    } else if (index === 2 && !this.isWearable) {
      SymbolGlyph(this.activeTab === this.infoTabIndex() ? $r('sys.symbol.info_circle_fill') : $r('sys.symbol.info_circle'))
        .fontSize(24)
        .fontColor([this.activeTab === this.infoTabIndex() ? this.accent() : HwColor.textSecondary])
    } else {
      SymbolGlyph(this.activeTab === this.tabMineIndex()
        ? $r('sys.symbol.person_fill') : $r('sys.symbol.person'))
        .fontSize(24)
        .fontColor([this.activeTab === this.tabMineIndex()
          ? HwColor.primary : HwColor.textSecondary])
    }
  }

  /** 「我的」在每个平台的索引：手机/平板是 3，穿戴是 2 */
  private tabMineIndex(): number {
    return this.isWearable ? 2 : 3;
  }

  @Builder
  tabItem(index: number) {
    Column({ space: 4 }) {
      this.tabIcon(index)
      Text(this.tabLabel(index))
        .fontSize(12)
        .fontColor(this.activeTab === index ? HwColor.primary : HwColor.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(this.isWideScreen ? 64 : 56)
    .justifyContent(FlexAlign.Center)
  }

  /** 底栏未选中图标色。走方法避免在表达式里直接读模块级对象（登记不上依赖） */
  private tabInactiveColor(): string {
    return HwColor.textSecondary;
  }

  /**
   * 底栏样式。
   *
   * **高亮色必须读 `this.accent()`，不能写 `HwColor.primary`。**
   * 后者是模块级对象的属性，ArkUI 按表达式登记依赖时读不到它，
   * 切主题色后底栏选中图标会一直停在上一套配色——这正是「换主题色后
   * 底栏高亮没实时更换」的原因。`this.accent()` 读的是订阅变量，
   * 切色时本方法会重新求值并下发新的 BottomTabBarStyle。
   */
  tabBarStyle(index: number): BottomTabBarStyle {
    if (index === 0) {
      const homeNormal = new SymbolGlyphModifier($r('sys.symbol.house'));
      homeNormal.fontColor([this.tabInactiveColor()]);
      const homeSelected = new SymbolGlyphModifier($r('sys.symbol.house_fill'));
      homeSelected.fontColor([this.accent()]);
      return new BottomTabBarStyle({ normal: homeNormal, selected: homeSelected }, '首页');
    }
    if (index === 1) {
      const msgNormal = new SymbolGlyphModifier($r('sys.symbol.envelope'));
      msgNormal.fontColor([this.tabInactiveColor()]);
      const msgSelected = new SymbolGlyphModifier($r('sys.symbol.envelope_fill'));
      msgSelected.fontColor([this.accent()]);
      return new BottomTabBarStyle({ normal: msgNormal, selected: msgSelected }, '消息');
    }
    if (index === 2 && !this.isWearable) {
      const infoNormal = new SymbolGlyphModifier($r('sys.symbol.info_circle'));
      infoNormal.fontColor([this.tabInactiveColor()]);
      const infoSelected = new SymbolGlyphModifier($r('sys.symbol.info_circle_fill'));
      infoSelected.fontColor([this.accent()]);
      return new BottomTabBarStyle({ normal: infoNormal, selected: infoSelected }, '信息');
    }
    const mineNormal = new SymbolGlyphModifier($r('sys.symbol.person'));
    mineNormal.fontColor([this.tabInactiveColor()]);
    const mineSelected = new SymbolGlyphModifier($r('sys.symbol.person_fill'));
    mineSelected.fontColor([this.accent()]);
    return new BottomTabBarStyle({ normal: mineNormal, selected: mineSelected }, '我的');
  }

  @Builder
  tabHeader() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(this.pageTitle())
          .fontFamily(this.appFontFamily(this.pageTitle()))
          .fontWeight(this.appFontWeight())
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(HwColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.activeTab === this.infoTabIndex() && this.selectedHomeName.length > 0) {
          Text(this.selectedHomeName)
            .fontFamily(this.appFontFamily(this.selectedHomeName))
            .fontWeight(this.appFontWeight())
            .fontSize(12)
            .fontColor(HwColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.activeTab === 0) {
        // 首页顶栏三个圆形按钮：切换家庭 + 列表回正 + 刷新。
        // 家庭切换此前以「避免三个圆钮挤在一起」为由移除过，现按需求加回；
        // 手机（非宽屏）看不到这段自绘顶栏，那边走系统标题栏的 menu，动作是同一个。
        IconCircleButton({
          symbol: $r('sys.symbol.arrow_left_arrow_right'),
          buttonSize: 36,
          iconSize: 18,
          onAction: (): void => {
            this.openFamilySelectPage();
          }
        })
        IconCircleButton({
          symbol: $r('sys.symbol.rectangle_split_2x1'),
          buttonSize: 36,
          iconSize: 18,
          onAction: (): void => {
            FeedbackLogService.recordOperation('UI', '列表回正');
            this.resetPaneScrolls();
          }
        })
        IconCircleButton({
          symbol: $r('sys.symbol.arrow_counterclockwise'),
          buttonSize: 36,
          iconSize: 18,
          buttonEnabled: !this.loading,
          onAction: (): void => {
            FeedbackLogService.recordOperation('UI', '刷新首页数据');
            this.loadData(true);
          }
        })
      } else if (this.activeTab === this.infoTabIndex()) {
        // 信息页顶栏：回正 + 刷新
        IconCircleButton({
          symbol: $r('sys.symbol.arrow_counterclockwise'),
          buttonSize: 36,
          iconSize: 18,
          buttonEnabled: !this.infoLoading,
          onAction: (): void => {
            FeedbackLogService.recordOperation('UI', '刷新信息页数据');
            this.loadInfoData(false);
          }
        })
      }
    }
    .width('100%')
    .height(56 + this.statusBarHeight)
    .padding({ left: 20, right: 20, top: this.statusBarHeight })
  }

  // ==================== 首页：检索 / 房间 / 设备卡 ====================

  /**
   * 检索 + 排序入口卡。
   * 卡片本身承载输入框与排序菜单（ArkTS 不允许在 MaterialCard 尾随闭包后链式挂
   * bindSheet，所以改名 sheet 挂在外面包一层的 Column 上）。
   */

  @Builder
  homeSearchCard() {
    // 刻意不用自定义组件包装：搜索框此前反复「点不动」，自定义组件的材质承载层
    // 与外壳 onClick 都可能影响 TextInput 的焦点获取。这里退回最朴素的结构，
    // TextInput 直接暴露在最上层，没有任何中间层可能拦截触摸。
    Row({ space: HwSpace.sm }) {
      // 不放开头的搜索图标：图标占宽且与输入框的占位文案重复表意，
      // 去掉后输入区域更宽，视觉也更干净。
      Stack() {
        // 光感底衬：TextInput 不在系统材质的生效清单里，直接挂 systemMaterial 不渲染，
        // 所以用 ToggleType.Button 承载材质（真机实测只有 Toggle 家族稳定出材质）。
        // 不设任何颜色属性——透明色会抑制材质；底衬只负责画材质，不参与命中。
        Toggle({ type: ToggleType.Button, isOn: false })
          .width(LayoutPolicy.matchParent)
          .height(LayoutPolicy.matchParent)
          .borderRadius(HwRadius.pill)
          .clip(true)
          .enabled(false)
          .focusable(false)
          .accessibilityLevel('no')
          .hitTestBehavior(HitTestMode.None)
          .attributeModifier({
            applyNormalAttribute: (instance: ToggleAttribute): void => {
              applyMaterialCarrier(instance, true);
            }
          })

        TextInput({ text: this.searchKeyword, placeholder: '搜索设备名称、型号或房间' })
          .width('100%')
          .height(this.isWearable ? 32 : 36)
          .backgroundColor(Color.Transparent)
          .padding({ left: HwSpace.md, right: HwSpace.md })
          .fontSize(14)
          .placeholderFont({ size: 14 })
          .fontFamily(this.appFontFamily('搜索设备名称、型号或房间'))
          .fontColor(HwColor.textPrimary)
          .placeholderColor(HwColor.textSecondary)
          .caretColor(this.accent())
          .onChange((value: string) => {
            this.searchKeyword = value;
            this.updateFilteredDevices();
          })
      }
      .layoutWeight(1)
      .height(this.isWearable ? 32 : 36)

      if (this.searchKeyword.length > 0) {
        IconCircleButton({
          symbol: $r('sys.symbol.xmark'),
          buttonSize: 28,
          iconSize: 14,
          tint: HwColor.textSecondary,
          onAction: (): void => {
            this.clearSearch();
          }
        })
      }
      IconCircleButton({
        symbol: $r('sys.symbol.line_3_horizontal'),
        buttonSize: 32,
        iconSize: 16,
        tint: HwColor.textPrimary,
        onAction: (): void => {
          this.openSortSheet();
        }
      })
    }
    .width('100%')
    .height(44)
    // 不额外加左右内边距：设备卡片是「撑满内容区、无外边距」，检索行只有同样贴齐
    // 内容区左右边缘，输入框 + 排序按钮的总宽才与下方设备卡片等宽。
    .padding(0)
    .alignItems(VerticalAlign.Center)
  }

  /** 房间筛选胶囊的底色：随沉浸光感的开关而变化 */
  private roomChipBackground(chip: RoomChip): ResourceColor {
    if (this.selectedRoomKey === chip.key) {
      // 开启沉浸光感时用主题色做底，上面再叠一层材质；关闭时是深色胶囊
      return this.immersiveLightOn ? this.accent() : HwColor.textPrimary;
    }
    return this.immersiveLightOn ? withAlpha(HwColor.textPrimary, 0.06) : Color.Transparent;
  }

  /** 房间筛选胶囊的文字颜色 */
  private roomChipTextColor(chip: RoomChip): string {
    if (this.selectedRoomKey === chip.key) {
      return this.immersiveLightOn ? onAccentColor(this.accent()) : HwColor.background;
    }
    return this.immersiveLightOn ? HwColor.textPrimary : HwColor.textSecondary;
  }

  @Builder
  roomChip(chip: RoomChip) {
    // 两种外观：沉浸光感开启时是「主题色玻璃」胶囊（底色之上叠材质），关闭时是扁平的深色胶囊。
    // 尺寸由文字决定：承载层用 matchParent 跟随内容，既不会塌成 0，也不会撑满整行。
    Stack() {
      Row()
        .width(LayoutPolicy.matchParent)
        .height(LayoutPolicy.matchParent)
        .borderRadius(HwRadius.pill)
        .backgroundColor(this.roomChipBackground(chip))

      if (this.immersiveLightOn) {
        // 小尺寸胶囊关掉材质自带投影，否则看起来像「按钮背后顶了一层影子」
        MaterialCardLayer({ layerRadius: HwRadius.pill, layerShadow: false })
      }

      Row() {
        Text(chip.name)
          .fontFamily(this.appFontFamily(chip.name))
          .fontWeight(this.selectedRoomKey === chip.key ? FontWeight.Medium : this.appFontWeight())
          .fontSize(this.isWearable ? 12 : 14)
          .fontColor(this.roomChipTextColor(chip))
          .maxLines(1)
      }
      .alignItems(VerticalAlign.Center)
      .padding({ left: HwSpace.lg, right: HwSpace.lg })
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no')
    }
    .height(34)
    .onClick((): void => {
      this.selectRoom(chip.key);
    })
  }

  /** 房间 chips 横向滚动条：房间多时靠滑动而不是换行，避免占掉首屏高度 */
  @Builder
  roomChipBar() {
    Scroll() {
      Row({ space: HwSpace.sm }) {
        // key 里带上主题色、选中态、深浅色模式与沉浸光感开关：ForEach 对同 key 会复用旧组件，
        // 只改 HwColor 属性不会让复用的组件换色，必须让 key 变化以强制重建。
        ForEach(this.roomChips, (chip: RoomChip) => {
          this.roomChip(chip)
        }, (chip: RoomChip) =>
        `${chip.key}_${chip.count}_${this.selectedRoomKey === chip.key ? 1 : 0}_${this.accentColor}_${this.isDarkMode ? 1 : 0}_${this.immersiveLightOn ? 1 : 0}`)
      }
      .height(36)
      .alignItems(VerticalAlign.Center)
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .width('100%')
    .height(36)
  }

  /** 关闭状态电源按钮的描边色：浅色模式浅灰，深色模式提亮一档，保证在卡片上看得见 */
  private switchOutlineColor(): string {
    return this.isDarkMode ? '#55555F' : '#D5D6DC';
  }

  /**
   * 设备卡上的快捷电源按钮（米家风格）。
   *
   * 开 = 反色实心圆（深底 + 浅色图标），关 = 描边圆 + 灰色图标；
   * 状态未知时同样画成描边圆，避免「不确定」被当成「已关」误触。
   */
  @Builder
  deviceQuickSwitch(device: XiaomiDevice) {
    IconCircleButton({
      symbol: $r('sys.symbol.power'),
      buttonSize: 34,
      iconSize: 17,
      tint: this.isQuickPowerOn(device) ? HwColor.background : HwColor.textSecondary,
      solidColor: this.isQuickPowerOn(device) ? HwColor.textPrimary : '',
      ringColor: this.isQuickPowerOn(device) ? '' : this.switchOutlineColor(),
      onAction: (): void => {
        // 卡片自身也有 onClick，用标记把这次点击从「进详情」里摘掉
        this.quickSwitchTapHandled = true;
        this.toggleQuickSwitch(device);
      }
    })
  }

  /** 快捷开关的实时状态是否已读到。未读到时状态文字不冒充「已关闭」 */
  private isQuickPowerStateKnown(device: XiaomiDevice): boolean {
    return this.quickPowerStates[device.did] !== undefined;
  }

  /**
   * 设备卡的状态文字。
   *
   * 已读到开关状态：显示「已开启 / 已关闭」；
   * 还没读到（没有电源属性的设备，或刚进首页尚未返回）：显示位置，没有位置则显示在线状态。
   */
  private deviceStatusText(device: XiaomiDevice): string {
    if (this.isQuickPowerStateKnown(device)) {
      return this.isQuickPowerOn(device) ? '已开启' : '已关闭';
    }
    return this.deviceLocation(device).length > 0
      ? this.deviceLocation(device)
      : (device.online ? '在线' : '离线');
  }

  /** 状态文字颜色：已开启用绿色，其余用副文灰 */
  private deviceStatusColor(device: XiaomiDevice): string {
    return this.isQuickPowerOn(device) ? HwColor.online : HwColor.textSecondary;
  }

  /** 设备图标颜色：已开启时用设备类型的彩色，关闭或未知时为灰色 */
  private deviceIconColor(device: XiaomiDevice): string {
    if (this.isQuickPowerOn(device)) {
      return toneIconColor(deviceToneFor(device.model, device.name), this.isDarkMode);
    }
    return HwColor.textSecondary;
  }

  /** 设备卡片底色：已开启时按设备类型染一层淡色渐变，关闭或未知时为空（使用全局卡片底色） */
  private deviceCardGradient(device: XiaomiDevice): string[] {
    if (this.isQuickPowerOn(device)) {
      return toneCardGradient(deviceToneFor(device.model, device.name), this.isDarkMode);
    }
    return [];
  }

  /** 设备卡的状态行：已知开关状态时显示「已开启 / 已关闭」，否则显示在线圆点 + 位置 */
  @Builder
  deviceStatusLine(device: XiaomiDevice) {
    Row({ space: HwSpace.xs }) {
      if (!this.isQuickPowerStateKnown(device)) {
        Column()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(device.online ? HwColor.online : '#B8BEC7')
      }
      Text(this.deviceStatusText(device))
        .fontFamily(this.appFontFamily(this.deviceStatusText(device)))
        .fontWeight(this.appFontWeight())
        .fontSize(this.isWearable ? 11 : 12)
        .fontColor(this.deviceStatusColor(device))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  /**
   * 卡片点击的公共处理：快捷开关吃掉的那次点击不进详情页。
   *
   * 快捷开关叠在卡片上，它的 onClick 与卡片的 onClick 都会触发；点开关时
   * 打上 quickSwitchTapHandled 标记，卡片这一侧看到标记就只清标记、不跳页。
   * 路由器要先进风险提示（本软件不支持控制路由器，但允许手动改参数）。
   */
  private handleDeviceCardTap(device: XiaomiDevice): void {
    if (this.quickSwitchTapHandled) {
      this.quickSwitchTapHandled = false;
      return;
    }
    FeedbackLogService.recordOperation('UI', `点击设备 ${this.homeDisplayName(device)} (${device.did})`);
    if (this.isRouterDevice(device)) {
      this.showRouterWarningDialog(device.did);
    } else {
      this.pageInfos.pushPathByName('deviceDetail', new DeviceDetailRouteParam(device.did));
    }
  }

  @Builder
  deviceCard(device: XiaomiDevice) {
    MaterialCard({
      cardSpace: 6,
      cardRadius: this.isWearable ? 16 : HwRadius.card,
      cardPadding: this.cardPadding(),
      cardGradient: this.deviceCardGradient(device),
      cardHoverEffect: HoverEffect.Highlight,
      cardFocusable: true,
      // 菜单走长按：bindMenu 在触摸屏上由「点击」触发，点一下卡片就弹菜单是误触。
      cardOnLongPress: (): void => {
        this.openDeviceActionSheet(device);
      },
      cardOnClick: () => {
        this.handleDeviceCardTap(device);
      }
    }) {
      Row({ space: HwSpace.sm }) {
        // 设备图标统一用系统符号且不带底色：原先给图标垫了一层圆角色块，
        // 在浅色光感卡面上会显出多余的小方块，改为透明底直接放符号。
        SymbolGlyph(this.deviceSymbol(device))
          .fontSize(this.isWearable ? 30 : 34)
          .fontColor([this.deviceIconColor(device)])
          .width(this.isWearable ? 32 : 38)
          .height(this.isWearable ? 32 : 38)

        Column({ space: 2 }) {
          Row({ space: HwSpace.xs }) {
            if (this.isFavoriteDevice(device.did)) {
              SymbolGlyph($r('sys.symbol.star_fill'))
                .fontSize(12)
                .fontColor(['#F0A020'])
            }
            Text(this.homeDisplayName(device))
              .fontFamily(this.appFontFamily(this.homeDisplayName(device)))
              .fontWeight(this.appFontWeight())
              .fontSize(this.isWearable ? 13 : 15)
              .fontColor(HwColor.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          this.deviceStatusLine(device)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // quickPowerVersion 作为渲染依赖：属性后台解析完成后这里会重新求值
        if (this.quickPowerVersion >= 0 && this.hasQuickSwitch(device)) {
          this.deviceQuickSwitch(device)
        }

        if (this.isFavoriteDevice(device.did)) {
          IconCircleButton({
            symbol: $r('sys.symbol.star_fill'),
            buttonSize: 34,
            iconSize: 17,
            tint: '#F0A020',
            onAction: (): void => {
              this.toggleDeviceFavorite(device.did);
            }
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  /**
   * 双列模式的设备网格（设置 → 双列模式）。
   *
   * 用 `Flex(wrap)` 而不是 `Grid`：Grid 需要给定行高，卡片会被强行拉成等高，
   * 名称长短不一的设备会留出大片空白；`Flex` 让每张卡按内容自适应。
   * 宽度是写死的 48.5%（见 DUAL_COLUMN_CARD_WIDTH），所以最后一张落单的卡
   * 只会占半宽，不会被拉伸成一整行。
   */
  @Builder
  deviceGrid() {
    Flex({
      wrap: FlexWrap.Wrap,
      justifyContent: FlexAlign.SpaceBetween,
      alignItems: ItemAlign.Start
    }) {
      // key 同整行卡：带上置顶态与主题色，避免 ForEach 复用旧组件导致图标 / 开关停在旧色
      ForEach(this.filteredDevices, (device: XiaomiDevice) => {
        Column() {
          this.deviceTileCard(device)
        }
        .width(DUAL_COLUMN_CARD_WIDTH)
        .margin({ bottom: 10 })
      }, (device: XiaomiDevice) =>
      `${device.did}_${this.favoriteDevices.indexOf(device.did) >= 0 ? 1 : 0}_${this.accentColor}`)
    }
    .width('100%')
  }

  /**
   * 双列模式下的设备卡（米家风格版式）。
   *
   * 整行卡是「图标 + 名称 + 开关」横排，压到半宽后名称、位置与开关会挤成一团，
   * 所以双列另起一套竖向版式：
   *
   *   - 顶行：设备图标在左上角，置顶星标与电源按钮在右上角；
   *   - 下方：名称与状态文字。
   *
   * 顶行始终有 38vp 高的图标托底，所以有没有电源按钮，同一行卡片都是等高的。
   * 设备开启时卡片按设备类型染一层淡色渐变，图标换成对应的彩色。
   */
  @Builder
  deviceTileCard(device: XiaomiDevice) {
    MaterialCard({
      cardSpace: HwSpace.sm,
      cardRadius: this.isWearable ? 16 : HwRadius.card,
      cardPadding: this.cardPadding(),
      cardGradient: this.deviceCardGradient(device),
      cardHoverEffect: HoverEffect.Highlight,
      cardFocusable: true,
      cardOnLongPress: (): void => {
        this.openDeviceActionSheet(device);
      },
      cardOnClick: () => {
        this.handleDeviceCardTap(device);
      }
    }) {
      Column({ space: HwSpace.sm }) {
        Row({ space: HwSpace.xs }) {
          // 图标同上：透明底直接放系统符号，不垫圆角色块
          SymbolGlyph(this.deviceSymbol(device))
            .fontSize(this.isWearable ? 30 : 34)
            .fontColor([this.deviceIconColor(device)])
            .width(this.isWearable ? 32 : 38)
            .height(this.isWearable ? 32 : 38)

          Blank()

          if (this.isFavoriteDevice(device.did)) {
            IconCircleButton({
              symbol: $r('sys.symbol.star_fill'),
              buttonSize: 30,
              iconSize: 15,
              tint: '#F0A020',
              onAction: (): void => {
                this.toggleDeviceFavorite(device.did);
              }
            })
          }

          // quickPowerVersion 作为渲染依赖：属性后台解析完成后这里会重新求值
          if (this.quickPowerVersion >= 0 && this.hasQuickSwitch(device)) {
            this.deviceQuickSwitch(device)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 名称与状态：置顶星标不再重复画在名字前（右上角已有一颗可点的星），
        // 半宽卡里省下的横向空间留给名称本身
        Column({ space: 2 }) {
          Text(this.homeDisplayName(device))
            .fontFamily(this.appFontFamily(this.homeDisplayName(device)))
            // 设备名用中等字重；用户自定义了更粗的字重时以用户设置为准
            .fontWeight(this.appFontWeight() > 500 ? this.appFontWeight() : FontWeight.Medium)
            .fontSize(this.isWearable ? 13 : 15)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          this.deviceStatusLine(device)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .margin({ top: this.isWearable ? 4 : 12 })
      }
      .width('100%')
    }
  }

  /** 设备卡长按菜单：置顶 / 改名 / 详情，与卡片点击不冲突 */
  /** 设备卡片长按菜单的动作项：置顶 / 重命名 / 设备详情 */
  // ==================== 隐藏卡片 ====================
  /** 从云端完整列表里筛出当前家庭被隐藏的设备 */
  private refreshHiddenDevices(): void {
    const list: XiaomiDevice[] = [];
    for (let i = 0; i < this.allCloudDevices.length; i++) {
      const device = this.allCloudDevices[i];
      if (this.selectedHomeId !== ALL_HOMES_ID && device.homeId !== this.selectedHomeId) {
        continue;
      }
      if (DeviceRemovalStore.isRemoved(device.did)) {
        list.push(device);
      }
    }
    this.hiddenDeviceList = list;
  }

  /**
   * 隐藏设备卡片（长按菜单里选择）。
   *
   * 只在本机把它从首页和信息页的列表里去掉，云端的家庭与设备不受影响；
   * 记录与「设备管理」的本地移除共用，可在「设备」标题下的「已隐藏 N 台」面板里恢复。
   */
  private hideDeviceCard(device: XiaomiDevice): void {
    DeviceRemovalStore.remove(device.did);
    this.applyDeviceVisibility();
    FeedbackLogService.recordOperation('UI', `隐藏设备卡片 ${this.homeDisplayName(device)} (${device.did})`);
    this.getUIContext().getPromptAction().showToast({
      message: `已隐藏「${this.homeDisplayName(device)}」，可在「设备」标题下恢复`
    });
  }

  /** 恢复一台被隐藏的设备 */
  private restoreDeviceCard(did: string): void {
    DeviceRemovalStore.restore(did);
    this.applyDeviceVisibility();
    FeedbackLogService.recordOperation('UI', `恢复设备卡片 ${did}`);
  }

  /** 恢复当前家庭里全部被隐藏的设备，并关闭面板 */
  private restoreAllHiddenDevices(): void {
    const list = this.hiddenDeviceList;
    for (let i = 0; i < list.length; i++) {
      DeviceRemovalStore.restore(list[i].did);
    }
    this.applyDeviceVisibility();
    this.showHiddenSheet = false;
    FeedbackLogService.recordOperation('UI', `恢复全部隐藏设备 ${list.length} 台`);
  }

  /**
   * 长按设备卡片的菜单项。
   *
   * 「添加桌面卡片」只在这台设备有可控制的电源开关时出现。
   */
  private deviceActions(device: XiaomiDevice): DeviceActionItem[] {
    const target = this.quickPowerTargets.get(device.did);
    const actions: DeviceActionItem[] = [
      {
        label: this.isFavoriteDevice(device.did) ? '取消置顶' : '置顶',
        icon: $r('sys.symbol.star_fill'),
        action: (): void => {
          this.toggleDeviceFavorite(device.did);
        }
      },
      {
        label: '重命名',
        icon: $r('sys.symbol.square_and_pencil'),
        action: (): void => {
          this.openRenameSheet(device.did);
        }
      },
      {
        label: '隐藏卡片',
        icon: $r('sys.symbol.trash'),
        action: (): void => {
          this.hideDeviceCard(device);
        }
      }
    ];
    if (target !== undefined && target.used) {
      const cardAction: DeviceActionItem = {
        label: '添加桌面卡片',
        icon: $r('sys.symbol.square_grid_2x2'),
        action: (): void => {
          this.addQuickCardFor(device);
        }
      };
      actions.push(cardAction);
    }
    const detailAction: DeviceActionItem = {
      label: '设备详情',
      icon: $r('sys.symbol.info_circle'),
      action: (): void => {
        this.pageInfos.pushPathByName('deviceDetail', new DeviceDetailRouteParam(device.did));
      }
    };
    actions.push(detailAction);
    return actions;
  }

  // ==================== 桌面卡片 ====================

  /**
   * 把温度、湿度、PM2.5 的平均值发布给环境卡。
   *
   * 温度按应用设置的显示单位换算：传感器上报的是摄氏度、应用设置为华氏度时，换算成华氏度。
   * 数据的采集时间取发布的那一刻，环境卡上的「多久前更新」就是按它显示的。
   *
   * @param temperatureUnit 第一台温度传感器上报的单位
   */
  private publishEnvironment(temperature: InfoMetricResult, humidity: InfoMetricResult,
    pm25: InfoMetricResult, temperatureUnit: string): void {
    const data = new EnvironmentData();
    data.temperature = temperature.range.count > 0
      ? this.displayTemperature(temperature.range.average, temperatureUnit) : null;
    data.temperatureUnit = this.temperatureFahrenheit ? '°F' : '°C';
    data.humidity = humidity.range.count > 0 ? humidity.range.average : null;
    data.pm25 = pm25.range.count > 0 ? pm25.range.average : null;
    data.updatedAt = Date.now();
    QuickCardStore.setEnvironment(data);
  }

  /**
   * 把环境数据来自哪些传感器发布给环境卡。
   *
   * 应用不在前台时，卡片服务刷新环境卡会按这份清单自己读取传感器，
   * 卡片上的数据和「多久前更新」都会跟着刷新。
   */
  private publishEnvironmentSensors(temperatureTargets: InfoPropertyTarget[], humidityTargets: InfoPropertyTarget[],
    pm25Targets: InfoPropertyTarget[]): void {
    const sensors = this.environmentSensorsOf('temperature', temperatureTargets);
    const humiditySensors = this.environmentSensorsOf('humidity', humidityTargets);
    const pm25Sensors = this.environmentSensorsOf('pm25', pm25Targets);
    for (let i = 0; i < humiditySensors.length; i++) {
      sensors.push(humiditySensors[i]);
    }
    for (let i = 0; i < pm25Sensors.length; i++) {
      sensors.push(pm25Sensors[i]);
    }
    QuickCardStore.setEnvironmentSensors(sensors);
  }

  private environmentSensorsOf(metric: string, targets: InfoPropertyTarget[]): EnvironmentSensor[] {
    const list: EnvironmentSensor[] = [];
    for (let i = 0; i < targets.length; i++) {
      const sensor = new EnvironmentSensor();
      sensor.metric = metric;
      sensor.did = targets[i].did;
      sensor.siid = targets[i].siid;
      sensor.piid = targets[i].piid;
      sensor.unit = targets[i].unit;
      list.push(sensor);
    }
    return list;
  }

  /**
   * 把首页读到的设备开关状态发布给显示设备的桌面卡片。
   *
   * 卡片服务刷新时直接使用这份状态，不必再联网，所以应用里开关一变化，卡片随即跟着变化。
   * 只发布当前列表里在线、并且读到过开关状态的设备；其余设备卡片仍会自己联网读取。
   *
   * @param force 为 true 时，状态与上次发布的内容相同也重新发布并刷新卡片。
   *              每读完一轮开关状态后使用，让上一次刷新失败的卡片也能对齐
   */
  private publishCardStates(force: boolean): void {
    const snapshot = new CardStatesSnapshot();
    for (let i = 0; i < this.allVisibleDevices.length; i++) {
      const device = this.allVisibleDevices[i];
      const readAt = this.quickPowerReadAt.get(device.did);
      if (readAt === undefined) {
        continue;
      }
      snapshot.on[device.did] = this.isQuickPowerOn(device);
      snapshot.readAt[device.did] = readAt;
    }
    const signature = QuickCardStore.statesSignature(snapshot);
    if (!force && signature === this.lastCardStatesSignature) {
      return;
    }
    this.lastCardStatesSignature = signature;
    QuickCardStore.setStates(snapshot);
    Logger.info(`cards: published ${Object.keys(snapshot.on).length} device states${force ? ' (after reading)' : ''}`);
    this.reloadDeviceCards();
  }

  /** 让显示设备的卡片（快捷开关、设备开关、全部设备、设备网格）各刷新一次 */
  private reloadDeviceCards(): void {
    for (let i = 0; i < IMPLEMENTED_CARD_KINDS.length; i++) {
      const kind = IMPLEMENTED_CARD_KINDS[i];
      if (kind !== CardKind.ENV) {
        this.reloadQuickCards(this.cardFormOf(kind).name);
      }
    }
  }

  /**
   * 把「常用设备清单」发布给显示多台设备的桌面卡片（全部设备卡、设备网格卡）。
   *
   * 清单按首页的排列顺序，只含可以开关的设备。清单与上次发布的内容相同时不刷新卡片，
   * 避免每次回到首页都让桌面上所有多设备卡片重新读取一遍设备状态。
   */
  private publishCardDevices(): void {
    const list: QuickCardBinding[] = [];
    const sorted = this.sortVisibleDevices(this.allVisibleDevices);
    for (let i = 0; i < sorted.length; i++) {
      const binding = this.quickCardBindingFor(sorted[i], CardKind.ALL);
      if (binding !== null) {
        list.push(binding);
      }
    }
    const before = QuickCardStore.groupDevicesRaw();
    QuickCardStore.setGroupDevices(list);
    if (QuickCardStore.groupDevicesRaw() === before) {
      return;
    }
    for (let i = 0; i < IMPLEMENTED_CARD_KINDS.length; i++) {
      if (!cardKindNeedsDevice(IMPLEMENTED_CARD_KINDS[i]) && IMPLEMENTED_CARD_KINDS[i] !== CardKind.ENV) {
        this.reloadQuickCards(this.cardFormOf(IMPLEMENTED_CARD_KINDS[i]).name);
      }
    }
  }

  /** 打开「选择卡片类型」的面板：从这里添加新的桌面卡片 */
  private openCardTypeSheet(): void {
    // 面板挂在首页内容上，从其他标签页进入时先切回首页
    this.activeTab = 0;
    this.showCardTypeSheet = true;
  }

  /** 目前已经实现、可以在应用里添加的卡片类型 */
  private availableCardForms(): CardFormInfo[] {
    const forms = cardForms();
    const list: CardFormInfo[] = [];
    for (let i = 0; i < forms.length; i++) {
      if (IMPLEMENTED_CARD_KINDS.indexOf(forms[i].kind) >= 0) {
        list.push(forms[i]);
      }
    }
    return list;
  }

  /** 按卡片类型找到它的配置 */
  private cardFormOf(kind: string): CardFormInfo {
    const forms = cardForms();
    for (let i = 0; i < forms.length; i++) {
      if (forms[i].kind === kind) {
        return forms[i];
      }
    }
    return forms[0];
  }

  /** 在「我的 → 桌面卡片」里选定了一种卡片 */
  private chooseCardForm(form: CardFormInfo): void {
    this.showCardTypeSheet = false;
    if (cardKindNeedsDevice(form.kind)) {
      // 显示单台设备的卡片：先选设备，再去系统页面添加
      this.quickCardKind = form.kind;
      this.openQuickCardPicker('');
      return;
    }
    this.openFormManager(form);
  }

  /**
   * 打开桌面卡片的设备选择面板。
   *
   * @param formId 为哪张桌面卡片选择设备。为空表示为接下来要添加的新卡片选择设备，
   *               这时新卡片的类型取 quickCardKind。
   */
  private openQuickCardPicker(formId: string): void {
    this.quickCardFormId = formId;
    // 选择面板挂在首页内容上，从其他标签页进入时先切回首页
    this.activeTab = 0;
    if (this.isGroupCard(formId)) {
      // 显示多台设备的卡片一次选一组设备，用单独的面板，并带上它已经选过的设备
      const binding = QuickCardStore.bindingFor(formId);
      this.quickCardGroupDids = binding === null ? [] : binding.dids.slice();
      this.showQuickCardGroupSheet = true;
    } else {
      this.showQuickCardSheet = true;
    }
    // 面板里只列出可以开关的设备，需要每台设备的电源属性都已解析
    this.loadQuickSwitchStates();
  }

  /** 这张桌面卡片是否显示多台设备（全部设备卡、设备网格卡） */
  private isGroupCard(formId: string): boolean {
    if (formId.length === 0) {
      return false;
    }
    const kind = QuickCardStore.kindOf(formId);
    return kind === CardKind.ALL || kind === CardKind.GRID;
  }

  /** 正在选择设备的多设备卡片最多显示几台设备：全部设备卡 4 台，设备网格卡 11 台 */
  private quickCardGroupCapacity(): number {
    return QuickCardStore.kindOf(this.quickCardFormId) === CardKind.GRID ? 11 : 4;
  }

  /** 在多设备卡片的选择面板里，这台设备是否已经勾选 */
  private isQuickCardGroupSelected(device: XiaomiDevice): boolean {
    return this.quickCardGroupDids.indexOf(device.did) >= 0;
  }

  /** 在多设备卡片的选择面板里勾选或取消一台设备 */
  private toggleQuickCardGroupDevice(device: XiaomiDevice): void {
    const next = this.quickCardGroupDids.slice();
    const index = next.indexOf(device.did);
    if (index >= 0) {
      next.splice(index, 1);
    } else {
      if (next.length >= this.quickCardGroupCapacity()) {
        this.getUIContext().getPromptAction().showToast({
          message: `这种卡片最多显示 ${this.quickCardGroupCapacity()} 台设备`
        });
        return;
      }
      next.push(device.did);
    }
    this.quickCardGroupDids = next;
  }

  /**
   * 保存多设备卡片显示的设备。
   *
   * 勾选的设备按首页的顺序排列。一台也没有勾选时，这张卡片回到默认的做法：显示首页顺序里的前几台。
   */
  private saveQuickCardGroupDevices(): void {
    const formId = this.quickCardFormId;
    const binding = QuickCardStore.bindingFor(formId);
    if (binding === null) {
      this.getUIContext().getPromptAction().showToast({ message: '没有找到这张桌面卡片，请点一下卡片标题再试' });
      return;
    }
    const dids: string[] = [];
    const candidates = this.quickCardCandidates();
    for (let i = 0; i < candidates.length; i++) {
      if (this.quickCardGroupDids.indexOf(candidates[i].did) >= 0) {
        dids.push(candidates[i].did);
      }
    }
    binding.dids = dids;
    QuickCardStore.bind(formId, binding);
    this.showQuickCardGroupSheet = false;
    this.quickCardFormId = '';
    FeedbackLogService.recordOperation('UI', `桌面卡片 ${formId} 选择显示 ${dids.length} 台设备`);
    this.reloadQuickCards(this.cardFormOf(binding.kind).name);
    this.getUIContext().getPromptAction().showToast({
      message: dids.length > 0 ? `桌面卡片已改为显示 ${dids.length} 台设备` : '桌面卡片已恢复为显示首页顺序里的前几台'
    });
  }

  /** 面板里列出的设备：当前列表里带快捷电源开关的那些 */
  private quickCardCandidates(): XiaomiDevice[] {
    const list: XiaomiDevice[] = [];
    for (let i = 0; i < this.allVisibleDevices.length; i++) {
      const device = this.allVisibleDevices[i];
      // quickPowerVersion 作为渲染依赖：电源属性解析完成后这里会重新求值
      if (this.quickPowerVersion >= 0 && this.hasQuickSwitch(device)) {
        list.push(device);
      }
    }
    return list;
  }

  /** 把设备整理成桌面卡片需要的信息；设备没有可控制的开关时返回 null */
  private quickCardBindingFor(device: XiaomiDevice, kind: string): QuickCardBinding | null {
    const target = this.quickPowerTargets.get(device.did);
    if (target === undefined || !target.used) {
      return null;
    }
    const binding = new QuickCardBinding();
    binding.kind = kind;
    binding.did = device.did;
    binding.name = this.homeDisplayName(device);
    binding.siid = target.siid;
    binding.piid = target.piid;
    binding.icon = cardIconFor(device.model, device.name);
    binding.tone = cardToneFor(device.model, device.name);
    return binding;
  }

  /** 在选择面板里选定了一台设备 */
  private chooseQuickCardDevice(device: XiaomiDevice): void {
    const formId = this.quickCardFormId;
    if (formId.length > 0 && QuickCardStore.bindingFor(formId) === null) {
      // 找不到这张卡片的记录时不做改动：否则这张卡片会被当成单台设备的卡片保存
      this.getUIContext().getPromptAction().showToast({ message: '没有找到这张桌面卡片，请点一下卡片标题再试' });
      return;
    }
    // 为已有的卡片选设备时，保持这张卡片原来的类型
    const kind = formId.length > 0 ? QuickCardStore.kindOf(formId) : this.quickCardKind;
    const binding = this.quickCardBindingFor(device, kind);
    if (binding === null) {
      this.getUIContext().getPromptAction().showToast({ message: '这台设备没有可以控制的开关' });
      return;
    }
    this.showQuickCardSheet = false;
    this.quickCardFormId = '';
    if (formId.length > 0) {
      // 为已有的桌面卡片选设备：直接绑定到这张卡片并刷新它
      QuickCardStore.bind(formId, binding);
      FeedbackLogService.recordOperation('UI', `桌面卡片 ${formId} 选择设备 ${binding.name} (${binding.did})`);
      this.reloadQuickCards(this.cardFormOf(kind).name);
      this.getUIContext().getPromptAction().showToast({ message: `桌面卡片已改为显示「${binding.name}」` });
      return;
    }
    this.prepareNewQuickCard(binding);
  }

  /**
   * 为接下来要添加的桌面卡片选定设备：记下设备，并打开系统的卡片管理页。
   *
   * 系统没有提供「应用直接把卡片添加到桌面」的接口，所以最后一步需要用户
   * 在打开的页面里点「添加到桌面」；新添加的卡片会显示这里记下的设备。
   */
  private prepareNewQuickCard(binding: QuickCardBinding): void {
    QuickCardStore.setPending(binding);
    FeedbackLogService.recordOperation('UI', `选择桌面卡片设备 ${binding.name} (${binding.did})`);
    this.openFormManager(this.cardFormOf(binding.kind));
    // 桌面上已经有这种卡片时一并刷新：还没有绑定设备的卡片会直接用上这次选的设备
    this.reloadQuickCards(this.cardFormOf(binding.kind).name);
  }

  /** 打开系统的卡片管理页，由用户在页面上把这种卡片添加到桌面 */
  private openFormManager(form: CardFormInfo): void {
    try {
      const params: Record<string, Object> = {};
      params[formInfo.FormParam.NAME_KEY] = form.name;
      params[formInfo.FormParam.MODULE_NAME_KEY] = 'entry';
      params[formInfo.FormParam.DIMENSION_KEY] = form.dimension;
      const want: Want = {
        bundleName: getContext(this).applicationInfo.name,
        abilityName: CARD_ABILITY_NAME,
        parameters: params
      };
      formProvider.openFormManager(want);
      if (cardKindNeedsDevice(form.kind)) {
        this.getUIContext().getPromptAction().showToast({
          message: `已选择「${QuickCardStore.lastBinding()?.name}」，请在接下来的页面里点「添加到桌面」`
        });
      } else if (form.kind === CardKind.ALL || form.kind === CardKind.GRID) {
        // 这两种卡片每一张都可以单独选设备：添加之后点卡片的标题进入应用选择
        this.getUIContext().getPromptAction().showToast({
          message: '添加后点一下卡片的标题，可以选择这张卡片显示的设备'
        });
      }
    } catch (err) {
      Logger.warn('open form manager failed, %{public}s', err instanceof Error ? err.message : String(err));
      this.getUIContext().getPromptAction().showToast({
        message: '没能打开卡片管理，请长按桌面上的「鸿米」图标，选择「服务卡片」添加'
      });
    }
  }

  /**
   * 让桌面上某一种卡片全部刷新一次。
   *
   * 已经绑定设备的卡片会读到最新状态；还没有绑定设备的卡片会直接用上刚刚选定的设备。
   *
   * @param formName 卡片在 form_config.json 里的名称；为空时刷新全部已实现的卡片
   */
  private reloadQuickCards(formName: string): void {
    const names: string[] = [];
    if (formName.length > 0) {
      names.push(formName);
    } else {
      const forms = this.availableCardForms();
      for (let i = 0; i < forms.length; i++) {
        names.push(forms[i].name);
      }
    }
    for (let i = 0; i < names.length; i++) {
      formProvider.reloadForms(getContext(this) as common.UIAbilityContext, 'entry', CARD_ABILITY_NAME,
        names[i]).catch((err: Error): void => {
        Logger.warn('reload cards failed, %{public}s', err.message);
      });
    }
  }

  /** 长按菜单里的「添加桌面卡片」：直接为这台设备准备一张快捷开关卡 */
  private addQuickCardFor(device: XiaomiDevice): void {
    const binding = this.quickCardBindingFor(device, CardKind.QUICK);
    if (binding === null) {
      this.getUIContext().getPromptAction().showToast({ message: '这台设备没有可以控制的开关' });
      return;
    }
    this.prepareNewQuickCard(binding);
  }

  /** 「选择卡片类型」面板 */
  @Builder
  cardTypeSheet() {
    MaterialSheetPanel() {
      Column({ space: HwSpace.md }) {
        Row({ space: HwSpace.sm }) {
          Column({ space: 4 }) {
            Text('添加桌面卡片')
              .fontFamily(this.appFontFamily('添加桌面卡片'))
              .fontWeight(this.appFontWeight())
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(HwColor.textPrimary)
            Text('选一种卡片，然后在弹出的页面里点「添加到桌面」')
              .fontFamily(this.appFontFamily('选一种卡片'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 32,
            iconSize: 16,
            tint: HwColor.textSecondary,
            onAction: (): void => {
              this.showCardTypeSheet = false;
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(this.availableCardForms(), (form: CardFormInfo) => {
          MaterialCard({
            cardDirection: FlexDirection.Row,
            cardSpace: HwSpace.sm,
            cardPadding: HwSpace.md,
            cardRadius: HwRadius.control,
            cardOnClick: (): void => {
              FeedbackLogService.recordOperation('UI', `选择桌面卡片类型 ${form.name}`);
              this.chooseCardForm(form);
            }
          }) {
            Column({ space: 2 }) {
              Text(form.label)
                .fontFamily(this.appFontFamily(form.label))
                .fontWeight(this.appFontWeight())
                .fontSize(15)
                .fontColor(HwColor.textPrimary)
              Text(form.desc)
                .fontFamily(this.appFontFamily(form.desc))
                .fontWeight(this.appFontWeight())
                .fontSize(12)
                .fontColor(HwColor.textSecondary)
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Text(form.size)
              .fontFamily(this.appFontFamily(form.size))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.primary)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(HwRadius.pill)
              .backgroundColor(withAlpha(HwColor.primary, 0.12))
          }
        }, (form: CardFormInfo) => `card_type_${form.name}`)

        Blank().height(this.navigationBarHeight)
      }
      .width('100%')
      .padding({ left: HwSpace.lg, right: HwSpace.lg, top: HwSpace.lg })
      .alignItems(HorizontalAlign.Start)
    }
  }

  /**
   * 桌面卡片的设备选择面板：列出可以开关的设备，点一台即选定。
   * 设备列表放在可滚动的容器里：面板的高度是固定的，设备多时要能滑动查看后面的设备。
   */
  @Builder
  quickCardDeviceSheet() {
    MaterialSheetPanel() {
      Column() {
        Row({ space: HwSpace.sm }) {
          Column({ space: 4 }) {
            Text(this.quickCardFormId.length > 0 ? '为桌面卡片选择设备' : '选择要显示的设备')
              .fontFamily(this.appFontFamily('为桌面卡片选择设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(HwColor.textPrimary)
            Text(this.quickCardFormId.length > 0
              ? '选一台设备，这张桌面卡片就会显示并控制它'
              : '选一台设备，然后在弹出的页面里点「添加到桌面」')
              .fontFamily(this.appFontFamily('选一台设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 32,
            iconSize: 16,
            tint: HwColor.textSecondary,
            onAction: (): void => {
              this.showQuickCardSheet = false;
              this.quickCardFormId = '';
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Column({ space: HwSpace.md }) {
            if (this.loading) {
              Row({ space: HwSpace.sm }) {
                LoadingProgress()
                  .width(20)
                  .height(20)
                  .color(HwColor.primary)
                Text('正在读取设备…')
                  .fontFamily(this.appFontFamily('正在读取设备'))
                  .fontWeight(this.appFontWeight())
                  .fontSize(14)
                  .fontColor(HwColor.textSecondary)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: HwSpace.xl, bottom: HwSpace.xl })
            } else if (this.quickCardCandidates().length === 0) {
              Text(this.quickPowerVersion >= 0 ? '没有找到可以开关的设备' : '正在读取设备的开关…')
                .fontFamily(this.appFontFamily('没有找到可以开关的设备'))
                .fontWeight(this.appFontWeight())
                .fontSize(14)
                .fontColor(HwColor.textSecondary)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: HwSpace.xl, bottom: HwSpace.xl })
            } else {
              ForEach(this.quickCardCandidates(), (device: XiaomiDevice) => {
                MaterialCard({
                  cardDirection: FlexDirection.Row,
                  cardSpace: HwSpace.sm,
                  cardPadding: HwSpace.md,
                  cardRadius: HwRadius.control,
                  cardOnClick: (): void => {
                    this.chooseQuickCardDevice(device);
                  }
                }) {
                  SymbolGlyph(this.deviceSymbol(device))
                    .fontSize(20)
                    .fontColor([this.isQuickPowerOn(device) ? HwColor.online : HwColor.textSecondary])
                  Column({ space: 2 }) {
                    Text(this.homeDisplayName(device))
                      .fontFamily(this.appFontFamily(this.homeDisplayName(device)))
                      .fontWeight(this.appFontWeight())
                      .fontSize(15)
                      .fontColor(HwColor.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.deviceStatusText(device))
                      .fontFamily(this.appFontFamily(this.deviceStatusText(device)))
                      .fontWeight(this.appFontWeight())
                      .fontSize(12)
                      .fontColor(HwColor.textSecondary)
                      .maxLines(1)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(15)
                    .fontColor([HwColor.textSecondary])
                }
              }, (device: XiaomiDevice) => `quick_card_${device.did}_${this.isQuickPowerOn(device) ? 1 : 0}`)
            }

            Blank().height(this.navigationBarHeight)
          }
          .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')
      .padding({ left: HwSpace.lg, right: HwSpace.lg, top: HwSpace.lg })
    }
  }

  /**
   * 多设备卡片（全部设备卡、设备网格卡）的设备选择面板：勾选这张卡片要显示的设备。
   *
   * 每一张这样的卡片可以单独选设备。面板从卡片标题点入时打开，所以总是针对一张已经在桌面上的卡片。
   * 设备列表同样放在可滚动的容器里。
   */
  @Builder
  quickCardGroupSheet() {
    MaterialSheetPanel() {
      Column() {
        Row({ space: HwSpace.sm }) {
          Column({ space: 4 }) {
            Text('选择这张卡片显示的设备')
              .fontFamily(this.appFontFamily('选择这张卡片显示的设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(HwColor.textPrimary)
            Text(`已选 ${this.quickCardGroupDids.length} 台，最多 ${this.quickCardGroupCapacity()} 台；一台也不选时显示首页顺序里的前几台`)
              .fontFamily(this.appFontFamily('已选'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 32,
            iconSize: 16,
            tint: HwColor.textSecondary,
            onAction: (): void => {
              this.showQuickCardGroupSheet = false;
              this.quickCardFormId = '';
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Scroll() {
          Column({ space: HwSpace.sm }) {
            if (this.loading) {
              Row({ space: HwSpace.sm }) {
                LoadingProgress()
                  .width(20)
                  .height(20)
                  .color(HwColor.primary)
                Text('正在读取设备…')
                  .fontFamily(this.appFontFamily('正在读取设备'))
                  .fontWeight(this.appFontWeight())
                  .fontSize(14)
                  .fontColor(HwColor.textSecondary)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: HwSpace.xl, bottom: HwSpace.xl })
            } else if (this.quickCardCandidates().length === 0) {
              Text(this.quickPowerVersion >= 0 ? '没有找到可以开关的设备' : '正在读取设备的开关…')
                .fontFamily(this.appFontFamily('没有找到可以开关的设备'))
                .fontWeight(this.appFontWeight())
                .fontSize(14)
                .fontColor(HwColor.textSecondary)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: HwSpace.xl, bottom: HwSpace.xl })
            } else {
              ForEach(this.quickCardCandidates(), (device: XiaomiDevice) => {
                MaterialCard({
                  cardDirection: FlexDirection.Row,
                  cardSpace: HwSpace.sm,
                  cardPadding: HwSpace.md,
                  cardRadius: HwRadius.control,
                  cardOnClick: (): void => {
                    this.toggleQuickCardGroupDevice(device);
                  }
                }) {
                  SymbolGlyph(this.deviceSymbol(device))
                    .fontSize(20)
                    .fontColor([this.isQuickPowerOn(device) ? HwColor.online : HwColor.textSecondary])
                  Column({ space: 2 }) {
                    Text(this.homeDisplayName(device))
                      .fontFamily(this.appFontFamily(this.homeDisplayName(device)))
                      .fontWeight(this.appFontWeight())
                      .fontSize(15)
                      .fontColor(HwColor.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.deviceStatusText(device))
                      .fontFamily(this.appFontFamily(this.deviceStatusText(device)))
                      .fontWeight(this.appFontWeight())
                      .fontSize(12)
                      .fontColor(HwColor.textSecondary)
                      .maxLines(1)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  // 右侧的勾选标记：勾选为主题色的实心圆加对勾，未勾选为空心圆
                  SymbolGlyph(this.isQuickCardGroupSelected(device)
                    ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
                    .fontSize(22)
                    .fontColor([this.isQuickCardGroupSelected(device) ? HwColor.primary : HwColor.textSecondary])
                }
              }, (device: XiaomiDevice) => `quick_card_group_${device.did}_${this.isQuickCardGroupSelected(device) ? 1 : 0}`)
            }

            Blank().height(this.navigationBarHeight)
          }
          .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row({ space: HwSpace.sm }) {
          Button('恢复默认')
            .layoutWeight(1)
            .height(44)
            .fontSize(15)
            .backgroundColor(resolvePageBackground(this.isDarkMode, this.pageBackground))
            .fontColor(HwColor.textPrimary)
            .onClick((): void => {
              this.quickCardGroupDids = [];
              this.saveQuickCardGroupDevices();
            })
          Button('保存')
            .layoutWeight(1)
            .height(44)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(HwColor.primary)
            .fontColor(onAccentColor(this.accentOrPrimary()))
            .onClick((): void => {
              this.saveQuickCardGroupDevices();
            })
        }
        .width('100%')
        .padding({ top: HwSpace.md, bottom: HwSpace.sm })
      }
      .width('100%')
      .height('100%')
      .padding({ left: HwSpace.lg, right: HwSpace.lg, top: HwSpace.lg })
    }
  }

  /**
   * 长按设备卡片弹出的动作面板。
   *
   * 用 ActionSheet 而不是 bindMenu：bindMenu 在触摸屏上默认由点击触发，
   * 无法区分点击与长按，会出现「点一下卡片就弹菜单」的误触。
   */
  /**
   * 长按设备弹出的操作面板。
   *
   * 用自定义 bindSheet 而不是系统 showActionSheet：
   * 系统面板的样式（分割线、白底）与全局沉浸光感风格不一致，无法定制；
   * 这里复用工程的 MaterialCard + IconCircleButton，与其它弹窗观感统一。
   */
  private openDeviceActionSheet(device: XiaomiDevice): void {
    this.actionDevice = device;
    this.showDeviceActionSheet = true;
  }

  private closeDeviceActionSheet(): void {
    this.showDeviceActionSheet = false;
    this.actionDevice = null;
  }

  /** 排序方式选择面板（自定义，替代系统 showActionSheet 以统一观感） */
  @Builder
  sortSheet() {
    MaterialSheetPanel() {
      Column({ space: HwSpace.md }) {
        Row({ space: HwSpace.sm }) {
          Column({ space: 4 }) {
            Text('设备排序')
              .fontFamily(this.appFontFamily('设备排序'))
              .fontWeight(this.appFontWeight())
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(HwColor.textPrimary)
            Text('选择首页设备列表的排列方式')
              .fontFamily(this.appFontFamily('选择首页设备列表的排列方式'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 32,
            iconSize: 16,
            tint: HwColor.textSecondary,
            onAction: (): void => {
              this.showSortSheet = false;
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(SORT_MODES, (mode: SortModeOption) => {
          MaterialCard({
            cardDirection: FlexDirection.Row,
            cardSpace: HwSpace.sm,
            cardPadding: HwSpace.md,
            cardRadius: HwRadius.control,
            cardOnClick: (): void => {
              this.setDeviceSortMode(mode.key);
              this.showSortSheet = false;
            }
          }) {
            SymbolGlyph(this.deviceSortMode === mode.key
              ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
              .fontSize(18)
              .fontColor([this.deviceSortMode === mode.key ? this.accent() : HwColor.textSecondary])
            Text(mode.label)
              .fontFamily(this.appFontFamily(mode.label))
              .fontWeight(this.appFontWeight())
              .fontSize(15)
              .fontColor(HwColor.textPrimary)
              .layoutWeight(1)
          }
        }, (mode: SortModeOption) => `${mode.key}_${this.deviceSortMode === mode.key ? 1 : 0}_${this.accentColor}`)

        Blank().height(this.navigationBarHeight)
      }
      .width('100%')
      .padding({ left: HwSpace.lg, right: HwSpace.lg, top: HwSpace.lg })
      .alignItems(HorizontalAlign.Start)
    }
  }

  /** 长按设备后的操作面板内容（自定义，风格与全局光感统一） */
  @Builder
  deviceActionSheet() {
    MaterialSheetPanel() {
      Column({ space: HwSpace.md }) {
        Row({ space: HwSpace.sm }) {
          Column({ space: 4 }) {
            Text(this.actionDevice === null ? '' : this.homeDisplayName(this.actionDevice))
              .fontFamily(this.appFontFamily('设备操作'))
              .fontWeight(this.appFontWeight())
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(HwColor.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('长按设备卡片可再次唤起此面板')
              .fontFamily(this.appFontFamily('长按设备卡片可再次唤起此面板'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 32,
            iconSize: 16,
            tint: HwColor.textSecondary,
            onAction: (): void => {
              this.closeDeviceActionSheet();
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.actionDevice !== null) {
          ForEach(this.deviceActions(this.actionDevice), (item: DeviceActionItem) => {
            MaterialCard({
              cardDirection: FlexDirection.Row,
              cardSpace: HwSpace.sm,
              cardPadding: HwSpace.md,
              cardRadius: HwRadius.control,
              cardOnClick: (): void => {
                this.closeDeviceActionSheet();
                item.action();
              }
            }) {
              SymbolGlyph(item.icon)
                .fontSize(18)
                .fontColor([HwColor.primary])
              Text(item.label)
                .fontFamily(this.appFontFamily(item.label))
                .fontWeight(this.appFontWeight())
                .fontSize(15)
                .fontColor(HwColor.textPrimary)
                .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(15)
                .fontColor([HwColor.textSecondary])
            }
          }, (item: DeviceActionItem) => item.label)
        }

        Blank().height(this.navigationBarHeight)
      }
      .width('100%')
      .padding({ left: HwSpace.lg, right: HwSpace.lg, top: HwSpace.lg })
      .alignItems(HorizontalAlign.Start)
    }
  }

  /** 设备图标：统一走共享映射，保证与设备管理页完全一致 */
  private deviceSymbol(device: XiaomiDevice): Resource {
    return deviceSymbolFor(device.model, device.name);
  }
  /**
   * 骨架屏：用真卡片形状的占位块顶住首屏高度，加载完切真列表不会跳版。
   *
   * 双列模式下列数必须跟着变：骨架是单列、真列表变两列的话，加载完照样跳一次版，
   * 骨架屏就白做了。
   */
  @Builder
  deviceGridSkeleton() {
    if (this.dualColumnMode && !this.isWearable) {
      Flex({
        wrap: FlexWrap.Wrap,
        justifyContent: FlexAlign.SpaceBetween,
        alignItems: ItemAlign.Start
      }) {
        ForEach(this.skeletonPlaceholders, (item: number) => {
          Column() {
            this.deviceSkeletonTile()
          }
          .width(DUAL_COLUMN_CARD_WIDTH)
          .margin({ bottom: 10 })
        }, (item: number) => `home_skeleton_tile_${item}`)
      }
      .width('100%')
    } else {
      Column({ space: 10 }) {
        ForEach(this.skeletonPlaceholders, (item: number) => {
          this.deviceSkeletonRow()
        }, (item: number) => `home_skeleton_row_${item}`)
      }
      .width('100%')
    }
  }

  /** 整行卡的骨架：一块图标方块 + 右侧两行文字条 */
  @Builder
  deviceSkeletonRow() {
    MaterialCard({
      cardRadius: this.isWearable ? 16 : HwRadius.card,
      cardPadding: this.cardPadding(),
      cardMaterialEnabled: false,
      cardOpacity: 0.5
    }) {
      Row({ space: HwSpace.sm }) {
        Column()
          .width(this.isWearable ? 32 : 38)
          .height(this.isWearable ? 32 : 38)
          .borderRadius(HwRadius.control)
          .backgroundColor('#E3E4E8')
        Column({ space: HwSpace.sm }) {
          Column()
            .width('60%')
            .height(14)
            .borderRadius(4)
            .backgroundColor('#E3E4E8')
          Column()
            .width('38%')
            .height(12)
            .borderRadius(4)
            .backgroundColor('#ECECF0')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  /** 双列卡的骨架：方块在左上、文字条在下方，形状与双列真卡一致 */
  @Builder
  deviceSkeletonTile() {
    MaterialCard({
      cardRadius: this.isWearable ? 16 : HwRadius.card,
      cardPadding: this.cardPadding(),
      cardMaterialEnabled: false,
      cardOpacity: 0.5
    }) {
      Column({ space: HwSpace.sm }) {
        Column()
          .width(this.isWearable ? 32 : 38)
          .height(this.isWearable ? 32 : 38)
          .borderRadius(HwRadius.control)
          .backgroundColor('#E3E4E8')
        Column()
          .width('72%')
          .height(14)
          .borderRadius(4)
          .backgroundColor('#E3E4E8')
        Column()
          .width('46%')
          .height(12)
          .borderRadius(4)
          .backgroundColor('#ECECF0')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  /**
   * 「设备」分区标题 + 全部开关。
   *
   * 标题下方的说明是「N 台开启 / 共 M 台」；右侧的拨动开关汇总了当前列表里
   * 所有可开关设备的状态，部分开启时显示中间态（见 MasterSwitch）。
   */
  @Builder
  deviceSectionHeader() {
    Row() {
      Column({ space: 2 }) {
        Text('设备')
          .fontFamily(this.appFontFamily('设备'))
          .fontWeight(FontWeight.Bold)
          .fontSize(16)
          .fontColor(HwColor.textPrimary)
        Text(this.deviceCountSummary())
          .fontFamily(this.appFontFamily(this.deviceCountSummary()))
          .fontWeight(this.appFontWeight())
          .fontSize(12)
          .fontColor(HwColor.textSecondary)
        // 有被隐藏的设备时给出恢复入口：点标题区域打开恢复面板
        if (this.hiddenDeviceList.length > 0) {
          Text(`已隐藏 ${this.hiddenDeviceList.length} 台，点击恢复`)
            .fontFamily(this.appFontFamily('已隐藏，点击恢复'))
            .fontWeight(this.appFontWeight())
            .fontSize(12)
            .fontColor(this.accent())
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .onClick((): void => {
        this.showHiddenSheet = true;
      })

      // 全部开关要等至少一台设备的开关状态读回来才有意义；标题本身不等，避免列表被往下顶
      if (this.switchableDevices().length > 0) {
        Row({ space: HwSpace.sm }) {
          Text('全部开关')
            .fontFamily(this.appFontFamily('全部开关'))
            .fontWeight(this.appFontWeight())
            .fontSize(12)
            .fontColor(HwColor.textSecondary)
          MasterSwitch({
            state: this.masterSwitchState(),
            controlEnabled: !this.allSwitchBusy,
            onColor: this.accent(),
            offColor: this.switchOutlineColor(),
            onChange: (on: boolean): void => {
              this.toggleAllDevices(on);
            }
          })
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .padding({ left: HwSpace.xs, right: HwSpace.xs })
    .alignItems(VerticalAlign.Center)
  }

  /** 「已隐藏的设备」恢复面板：逐台恢复或全部恢复 */
  @Builder
  hiddenDevicesSheet() {
    MaterialSheetPanel() {
      Column({ space: HwSpace.md }) {
        Row({ space: HwSpace.sm }) {
          Column({ space: 4 }) {
            Text('已隐藏的设备')
              .fontFamily(this.appFontFamily('已隐藏的设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(HwColor.textPrimary)
            Text('只在本机列表里隐藏，云端的家庭与设备不受影响')
              .fontFamily(this.appFontFamily('只在本机列表里隐藏，云端的家庭与设备不受影响'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 32,
            iconSize: 16,
            tint: HwColor.textSecondary,
            onAction: (): void => {
              this.showHiddenSheet = false;
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(this.hiddenDeviceList, (device: XiaomiDevice) => {
          MaterialCard({
            cardDirection: FlexDirection.Row,
            cardSpace: HwSpace.sm,
            cardPadding: HwSpace.md,
            cardRadius: HwRadius.control
          }) {
            Column({ space: 2 }) {
              Text(this.homeDisplayName(device))
                .fontFamily(this.appFontFamily(this.homeDisplayName(device)))
                .fontWeight(this.appFontWeight())
                .fontSize(15)
                .fontColor(HwColor.textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.deviceLocation(device).length > 0
                ? this.deviceLocation(device)
                : (device.online ? '在线' : '离线'))
                .fontFamily(this.appFontFamily(device.online ? '在线' : '离线'))
                .fontWeight(this.appFontWeight())
                .fontSize(12)
                .fontColor(HwColor.textSecondary)
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Row() {
              Text('恢复')
                .fontFamily(this.appFontFamily('恢复'))
                .fontWeight(FontWeight.Medium)
                .fontSize(14)
                .fontColor(this.accent())
            }
            .height(30)
            .padding({ left: HwSpace.lg, right: HwSpace.lg })
            .borderRadius(HwRadius.pill)
            .backgroundColor(withAlpha(this.accent(), 0.12))
            .onClick((): void => {
              this.restoreDeviceCard(device.did);
            })
          }
        }, (device: XiaomiDevice) => `hidden_${device.did}`)

        if (this.hiddenDeviceList.length > 1) {
          Text('全部恢复')
            .fontFamily(this.appFontFamily('全部恢复'))
            .fontWeight(this.appFontWeight())
            .fontSize(14)
            .fontColor(this.accent())
            .padding({ top: HwSpace.sm, bottom: HwSpace.sm })
            .onClick((): void => {
              this.restoreAllHiddenDevices();
            })
        }

        Blank().height(this.navigationBarHeight)
      }
      .width('100%')
      .padding({ left: HwSpace.lg, right: HwSpace.lg, top: HwSpace.lg })
      .alignItems(HorizontalAlign.Start)
    }
  }

  /** 首页下拉刷新头：文案随 RefreshStatus 变化，给出「可以松手了」的反馈 */
  @Builder
  homeRefreshHeader() {
    Row({ space: HwSpace.xs }) {
      if (this.homeRefreshing) {
        LoadingProgress()
          .width(20)
          .height(20)
          .color(HwColor.primary)
      }
      Text(this.homeRefreshText)
        .fontFamily(this.appFontFamily(this.homeRefreshText))
        .fontWeight(this.appFontWeight())
        .fontSize(13)
        .fontColor(HwColor.textSecondary)
    }
    .width('100%')
    .height(44)
    .justifyContent(FlexAlign.Center)
  }

  /**
   * 消息页内容：完整消息列表。
   *
   * 消息接口必须带具体数字 homeId，所以「全部家庭」时逐家庭拉取后合并去重，
   * 这样在全部家庭视图下也能看到消息，而不是直接空列表。
   */
  @Builder
  messagesPane() {
    Column() {
      if (this.isWideScreen) {
        this.tabHeader()
      }
      Scroll(this.messageScroller) {
        Column({ space: 10 }) {
          Blank().height(this.isWideScreen ? 12 : this.topOffset())

          Row({ space: HwSpace.sm }) {
            Text(this.unreadMessageCount() > 0 ? `${this.unreadMessageCount()} 条未读` : '全部已读')
              .fontFamily(this.appFontFamily('未读'))
              .fontWeight(this.appFontWeight())
              .fontSize(13)
              .fontColor(this.unreadMessageCount() > 0 ? HwColor.primary : HwColor.textSecondary)
              .layoutWeight(1)
            if (this.unreadMessageCount() > 0) {
              Text('全部已读')
                .fontFamily(this.appFontFamily('全部已读'))
                .fontWeight(this.appFontWeight())
                .fontSize(13)
                .fontColor(HwColor.primary)
                .padding({ left: HwSpace.sm, right: HwSpace.sm, top: 4, bottom: 4 })
                .onClick((): void => {
                  this.markAllMessagesRead();
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.messageLoading && this.cloudMessages.length === 0) {
            LoadingProgress()
              .width(48)
              .height(48)
              .margin({ top: 40 })
          } else if (this.cloudMessages.length === 0) {
            if (this.messageLoadFailed && !this.guestMode) {
              // 请求失败要说清是失败：直接显示「暂无家庭消息」会让人以为账号里真的没有消息
              Text('家庭消息读取失败，点此重试')
                .fontFamily(this.appFontFamily('家庭消息读取失败，点此重试'))
                .fontWeight(this.appFontWeight())
                .fontSize(14)
                .fontColor(HwColor.danger)
                .margin({ top: 40 })
                .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                .onClick((): void => {
                  this.loadCloudMessages();
                })
            } else {
              // 游客态要说清「为什么没有」：消息来自云端，未登录时拉不到
              Text(this.guestMode ? '未登录，登录后可查看家庭消息' : '暂无家庭消息')
                .fontFamily(this.appFontFamily(this.guestMode ? '未登录，登录后可查看家庭消息' : '暂无家庭消息'))
                .fontWeight(this.appFontWeight())
                .fontSize(14)
                .fontColor(HwColor.textSecondary)
                .margin({ top: 40 })
            }
          } else {
            ForEach(this.cloudMessages, (item: MijiaMessageItem) => {
              this.messageRow(item)
            }, (item: MijiaMessageItem) => item.messageId)
          }

          Blank()
            .height(this.isWideScreen ? 24 : BOTTOM_BAR_HEIGHT + BOTTOM_BAR_MARGIN + this.navigationBarHeight + 24)
        }
        .width('100%')
        .constraintSize({
          maxWidth: this.isWideScreen ? MAX_CONTENT_WIDTH : '100%'
        })
        .padding({ left: this.contentPadding(), right: this.contentPadding() })
      }
      .width('100%')
      // 不再同时设 height('100%') 与 layoutWeight(1)：两套尺寸来源互相冲突，
      // 交给 layoutWeight 填满 Column 的剩余空间即可（对齐 CLink 的 Scroll 结构）。
      .align(this.cardsFromTop ? Alignment.Top : Alignment.Center)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }

  /** 单条消息行：未读左侧有主色圆点，点击标记已读 */
  @Builder
  messageRow(item: MijiaMessageItem) {
    Row({ space: HwSpace.sm }) {
      Circle()
        .width(8)
        .height(8)
        .fill(this.isMessageUnread(item) ? HwColor.primary : Color.Transparent)
      Column({ space: 2 }) {
        Row({ space: HwSpace.xs }) {
          Text(item.title)
            .fontFamily(this.appFontFamily(item.title))
            .fontWeight(this.appFontWeight())
            .fontSize(14)
            .fontWeight(this.isMessageUnread(item) ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.formatMessageTime(item.time))
            .fontFamily(this.appFontFamily(this.formatMessageTime(item.time)))
            .fontWeight(this.appFontWeight())
            .fontSize(11)
            .fontColor(HwColor.textSecondary)
            .maxLines(1)
        }
        .width('100%')
        if (item.desc.length > 0) {
          Text(item.desc)
            .fontFamily(this.appFontFamily(item.desc))
            .fontWeight(this.appFontWeight())
            .fontSize(12)
            .fontColor(HwColor.textSecondary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: HwSpace.sm, bottom: HwSpace.sm })
    .onClick((): void => {
      this.markMessageRead(item);
    })
  }

  @Builder
  homeEmptyHint() {
    Text(this.emptyDeviceHint())
      .fontFamily(this.appFontFamily(this.emptyDeviceHint()))
      .fontWeight(this.appFontWeight())
      .fontSize(14)
      .fontColor(HwColor.textSecondary)
      .width('100%')
      .textAlign(TextAlign.Center)
      .padding({ top: HwSpace.xl, bottom: HwSpace.xl })
  }

  @Builder
  homeTabContent() {
    Column({ space: 12 }) {
      // 只有首页使用较小的顶部留白，其他标签页仍用 topOffset()
      Blank().height(this.isWideScreen ? 12 : this.homeTopOffset())
      // 排序选择面板：同样挂在零尺寸 Column 上
      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showSortSheet, this.sortSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: false,
          backgroundColor: Color.Transparent,
          blurStyle: sheetBlurStyle(),
        })

      // 长按操作面板：挂在零尺寸 Column 上，避免影响布局
      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showDeviceActionSheet, this.deviceActionSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: false,
          backgroundColor: Color.Transparent,
          blurStyle: sheetBlurStyle(),
        })

      // 已隐藏设备的恢复面板：同样挂在零尺寸 Column 上
      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showHiddenSheet, this.hiddenDevicesSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: false,
          backgroundColor: Color.Transparent,
          blurStyle: sheetBlurStyle(),
        })

      // 「选择卡片类型」面板：从「我的 → 桌面卡片」进入时弹出
      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showCardTypeSheet, this.cardTypeSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: false,
          backgroundColor: Color.Transparent,
          blurStyle: sheetBlurStyle(),
        })

      // 桌面卡片的设备选择面板：从桌面卡片点入，或从「我的」、长按菜单进入时弹出
      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showQuickCardSheet, this.quickCardDeviceSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: false,
          backgroundColor: Color.Transparent,
          blurStyle: sheetBlurStyle(),
        })

      // 多设备卡片的设备选择面板：点「全部设备卡」「设备网格卡」的标题进入应用时弹出
      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showQuickCardGroupSheet, this.quickCardGroupSheet(), {
          height: SheetSize.MEDIUM,
          dragBar: true,
          showClose: false,
          backgroundColor: Color.Transparent,
          blurStyle: sheetBlurStyle(),
        })

      // 概览区：检索 + 房间筛选 + 一键关灯。设置页的「首页概览卡片」开关关闭时
      // 整块收起，只留设备列表。
      if (this.showOverviewCards) {
        this.homeSearchCard()
        if (this.roomChips.length > 1) {
          this.roomChipBar()
        }
      }

      // 「设备」分区标题：列表里只要有设备就显示；全部开关等开关状态读回来后再出现
      if (!this.loading && this.filteredDevices.length > 0) {
        this.deviceSectionHeader()
      }

      if (this.loading) {
        this.deviceGridSkeleton()
      }
      if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontFamily(this.appFontFamily(this.errorMessage))
          .fontWeight(this.appFontWeight())
          .fontSize(14)
          .fontColor(HwColor.danger)
      }
      if (this.statusMessage.length > 0) {
        Text(this.statusMessage)
          .fontFamily(this.appFontFamily(this.statusMessage))
          .fontWeight(this.appFontWeight())
          .fontSize(14)
          .fontColor(HwColor.primary)
      }
      if (!this.loading && this.errorMessage.length === 0 && this.devices.length > 0
        && this.filteredDevices.length === 0) {
        this.homeEmptyHint()
      }

      // 设备列表：默认整行单排；设置里打开「双列模式」后换成两列网格卡。
      // 穿戴设备屏幕太窄，半宽卡放不下名称与开关，强制保持单排。
      if (this.dualColumnMode && !this.isWearable) {
        this.deviceGrid()
      } else {
        Column({ space: 10 }) {
          // key 里必须带上 accentColor：ForEach 复用同 key 的项，键不变就不会重建卡片，
          // 卡内写死的 HwColor.primary（图标、快捷开关）在切主题色后会停在旧色。
          ForEach(this.filteredDevices, (device: XiaomiDevice) => {
            this.deviceCard(device)
          }, (device: XiaomiDevice) =>
          `${device.did}_${this.favoriteDevices.indexOf(device.did) >= 0 ? 1 : 0}_${this.accentColor}`)
        }
        .width('100%')
      }

      Blank()
        .height(this.isWideScreen ? 24 : BOTTOM_BAR_HEIGHT + BOTTOM_BAR_MARGIN + this.navigationBarHeight + 24)
    }
    .width('100%')
    .constraintSize({
      maxWidth: this.isWideScreen ? MAX_CONTENT_WIDTH : '100%'
    })
    .padding({ left: this.contentPadding(), right: this.contentPadding() })
  }

  private isRouterDevice(device: XiaomiDevice): boolean {
    return device.model.includes('router') || device.name.includes('路由');
  }

  private showRouterWarningDialog(did: string): void {
    this.getUIContext().showAlertDialog({
      title: '警告',
      message: '本软件暂不支持控制路由器，但您仍可手动修改这些参数',
      primaryButton: {
        value: '取消',
        fontColor: HwColor.primary,
        action: (): void => {
        }
      },
      secondaryButton: {
        value: '我已知悉风险并继续',
        fontColor: HwColor.danger,
        action: (): void => {
          this.pageInfos.pushPathByName('deviceDetail', new DeviceDetailRouteParam(did));
        }
      }
    });
  }

  /** 排序模式 chip：选中态用主色底 + 白字，和房间 chip 视觉语言一致 */
  @Builder
  homeSortChip(mode: string, label: string) {
    // 高亮类型与智能页的分类芯片一致：未选中给一层淡中性底，选中为主题色玻璃高亮。
    // 不依赖 Toggle 的 isOn 表现选中，避免它内部选中态的渲染时机导致
    // 「第一次点击颜色不对、第二次才正常」。
    Stack() {
      Row()
        .width(LayoutPolicy.matchParent)
        .height(LayoutPolicy.matchParent)
        .borderRadius(HwRadius.pill)
        .backgroundColor(this.deviceSortMode === mode
          ? this.accent() : withAlpha(HwColor.textPrimary, 0.06))

      // 小尺寸芯片关掉材质自带投影：applyShadow 默认为 true，
      // 那层投影在芯片上看起来就像「按钮背后顶了一层影子」。
      MaterialCardLayer({ layerRadius: HwRadius.pill, layerShadow: false })

      Text(label)
        .fontFamily(this.appFontFamily(label))
        .fontWeight(this.appFontWeight())
        .fontSize(this.isWearable ? 12 : 13)
        .fontColor(this.deviceSortMode === mode ? onAccentColor(this.accent()) : HwColor.textPrimary)
        .maxLines(1)
        .textAlign(TextAlign.Center)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')
    }
    .layoutWeight(1)
    .height(32)
    .onClick((): void => {
      this.setDeviceSortMode(mode);
    })
  }

  @Builder
  mineTabContent() {
    Column({ space: 14 }) {
      Blank().height(this.isWideScreen ? 12 : this.topOffset())

      MaterialCard({
        cardSpace: 12,
        cardRadius: HwRadius.card,
        cardPadding: HwSpace.lg,
        cardAlignItems: ItemAlign.Start
      }) {
        Row({ space: 12 }) {
          if (this.accountAvatarUrl.length > 0) {
            Image(this.accountAvatarUrl)
              .width(56)
              .height(56)
              .borderRadius(28)
              .objectFit(ImageFit.Cover)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.person_fill'))
                .fontSize(28)
                .fontColor([HwColor.textSecondary])
            }
            .width(56)
            .height(56)
            .borderRadius(28)
            .backgroundColor('#E8EAED')
          }
          Column({ space: 4 }) {
            Text(this.accountTitle())
              .fontFamily(this.appFontFamily(this.accountTitle()))
              .fontWeight(this.appFontWeight())
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(HwColor.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.accountSubtitle())
              .fontFamily(this.appFontFamily(this.accountSubtitle()))
              .fontWeight(this.appFontWeight())
              .fontSize(13)
              .fontColor(HwColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Divider()
          .color('#14000000')
          .margin({ top: HwSpace.md, bottom: HwSpace.md })

        // 游客态这一行是「登录」（把人送回登录页），已登录才是「退出登录」（红字 + 二次确认）
        Row({ space: 10 }) {
          if (this.guestMode) {
            SymbolGlyph($r('sys.symbol.person_crop_circle_fill'))
              .fontSize(18)
              .fontColor([this.accountActionColor()])
          } else {
            SymbolGlyph($r('sys.symbol.arrow_right_to_line'))
              .fontSize(18)
              .fontColor([HwColor.danger])
          }
          Text(this.accountActionLabel())
            .fontFamily(this.appFontFamily(this.accountActionLabel()))
            .fontWeight(this.appFontWeight())
            .fontSize(15)
            .fontColor(this.accountActionColor())
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          this.onAccountAction();
        })
      }

      // 首页展示偏好：排序模式与置顶管理放在「我的」里，避免首页再塞一排控件
      MaterialCard({
        cardRadius: HwRadius.card,
        cardSpace: HwSpace.md,
        cardPadding: HwSpace.lg,
        cardAlignItems: ItemAlign.Start
      }) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.rectangle_split_2x1'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Text('设备排序')
            .fontFamily(this.appFontFamily('设备排序'))
            .fontWeight(this.appFontWeight())
            .fontSize(15)
            .fontColor(HwColor.textPrimary)
            .layoutWeight(1)
          Text(this.deviceSortLabel())
            .fontFamily(this.appFontFamily(this.deviceSortLabel()))
            .fontWeight(this.appFontWeight())
            .fontSize(13)
            .fontColor(HwColor.textSecondary)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: HwSpace.sm }) {
          this.homeSortChip('smart', '在线优先')
          this.homeSortChip('name', '按名称')
          this.homeSortChip('room', '按房间')
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Divider()
          .color('#14000000')

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Column({ space: 2 }) {
            Text('置顶管理')
              .fontFamily(this.appFontFamily('置顶管理'))
              .fontWeight(this.appFontWeight())
              .fontSize(15)
              .fontColor(HwColor.textPrimary)
            Text(this.favoriteDevices.length > 0
              ? `已置顶 ${this.favoriteDevices.length} 台设备`
              : '长按首页设备卡片可置顶')
              .fontFamily(this.appFontFamily('置顶管理'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '打开置顶管理');
          this.showFavoriteSheet = true;
        })

        Divider()
          .color('#14000000')

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.square_grid_2x2'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Text('设备管理')
            .fontFamily(this.appFontFamily('设备管理'))
            .fontWeight(this.appFontWeight())
            .fontSize(15)
            .fontColor(HwColor.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '进入设备管理页');
          this.pageInfos.pushPathByName('deviceManage', new DeviceManageRouteParam());
        })

        Divider()
          .color('#14000000')

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.power'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Column({ space: 2 }) {
            Text('桌面卡片')
              .fontFamily(this.appFontFamily('桌面卡片'))
              .fontWeight(this.appFontWeight())
              .fontSize(15)
              .fontColor(HwColor.textPrimary)
            Text('把设备的开关放到桌面上')
              .fontFamily(this.appFontFamily('把设备的开关放到桌面上'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '打开桌面卡片的类型选择');
          this.openCardTypeSheet();
        })
      }

      MaterialCard({
        cardRadius: HwRadius.card
      }) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.house'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Text('房间')
            .fontFamily(this.appFontFamily('房间'))
            .fontWeight(this.appFontWeight())
            .fontSize(15)
            .fontColor(HwColor.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .padding(HwSpace.lg)
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '进入房间页');
          this.getUIContext().getRouter().pushUrl({ url: 'pages/RoomsPage' });
        })

        Divider()
          .color('#14000000')
          .margin({ left: HwSpace.lg, right: HwSpace.lg })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.bolt'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Column({ space: 2 }) {
            Text('智能')
              .fontFamily(this.appFontFamily('智能'))
              .fontWeight(this.appFontWeight())
              .fontSize(15)
              .fontColor(HwColor.textPrimary)
            Text('本地智能、自动化与手动场景')
              .fontFamily(this.appFontFamily('本地智能、自动化与手动场景'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .padding(HwSpace.lg)
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '进入智能页');
          this.getUIContext().getRouter().pushUrl({ url: 'pages/ScenePage' });
        })

        Divider()
          .color('#14000000')
          .margin({ left: HwSpace.lg, right: HwSpace.lg })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.leaf'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Column({ space: 2 }) {
            Text('耗材中心')
              .fontFamily(this.appFontFamily('耗材中心'))
              .fontWeight(this.appFontWeight())
              .fontSize(15)
              .fontColor(HwColor.textPrimary)
            Text('汇总各设备的滤芯、尘袋等耗材余量')
              .fontFamily(this.appFontFamily('汇总各设备的滤芯、尘袋等耗材余量'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .padding(HwSpace.lg)
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '进入耗材中心');
          this.getUIContext().getRouter().pushUrl({ url: 'pages/ConsumablesPage' });
        })

        Divider()
          .color('#14000000')
          .margin({ left: HwSpace.lg, right: HwSpace.lg })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Text('设置')
            .fontFamily(this.appFontFamily('设置'))
            .fontWeight(this.appFontWeight())
            .fontSize(15)
            .fontColor(HwColor.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .padding(HwSpace.lg)
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '进入设置页');
          this.getUIContext().getRouter().pushUrl({ url: 'pages/SettingsPage' });
        })

        Divider()
          .color('#14000000')
          .margin({ left: HwSpace.lg, right: HwSpace.lg })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.envelope'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Text('反馈')
            .fontFamily(this.appFontFamily('反馈'))
            .fontWeight(this.appFontWeight())
            .fontSize(15)
            .fontColor(HwColor.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .padding(HwSpace.lg)
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '进入反馈页');
          this.getUIContext().getRouter().pushUrl({ url: 'pages/FeedbackPage' });
        })

        Divider()
          .color('#14000000')
          .margin({ left: HwSpace.lg, right: HwSpace.lg })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(20)
            .fontColor([HwColor.textPrimary])
          Text('关于')
            .fontFamily(this.appFontFamily('关于'))
            .fontWeight(this.appFontWeight())
            .fontSize(15)
            .fontColor(HwColor.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(16)
            .fontColor([HwColor.textSecondary])
        }
        .width('100%')
        .padding(HwSpace.lg)
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          FeedbackLogService.recordOperation('UI', '进入关于页');
          this.getUIContext().getRouter().pushUrl({ url: 'pages/AboutPage' });
        })
      }

      Blank()
        .height(this.isWideScreen ? 24 : BOTTOM_BAR_HEIGHT + BOTTOM_BAR_MARGIN + this.navigationBarHeight + 24)
    }
    .width('100%')
    .constraintSize({
      maxWidth: this.isWideScreen ? MAX_CONTENT_WIDTH : '100%'
    })
    .padding({ left: this.contentPadding(), right: this.contentPadding() })
  }

  @Builder
  infoMetricCard($$: InfoMetricCardConfig) {
    MaterialCard({
      cardRadius: HwRadius.card,
      cardHoverEffect: HoverEffect.Highlight,
      cardOnClick: (): void => {
        $$.action();
      }
    }) {
      // 固定高度由内容容器自己撑开卡片，取代原先挂在卡片容器上的 .height()：
      // 尾随闭包形式的自定义组件后面不能链式调用属性，卡片高度只能从内容侧给。
      Column({ space: 6 }) {
        Text($$.title)
          .fontFamily(this.appFontFamily($$.title))
          .fontWeight(this.appFontWeight())
          .fontSize(20)
          .fontWeight(FontWeight.Medium)
          .fontColor(HwColor.textPrimary)
        Text($$.rangeText)
          .fontFamily(this.appFontFamily($$.rangeText))
          .fontWeight(this.appFontWeight())
          .fontSize(13)
          .fontColor(HwColor.textSecondary)
        if (this.infoShowMoreContent && $$.moreText.length > 0) {
          Text($$.moreText)
            .fontFamily(this.appFontFamily($$.moreText))
            .fontWeight(this.appFontWeight())
            .fontSize(13)
            .fontColor(HwColor.textSecondary)
        }
      }
      .width('100%')
      .height(INFO_CARD_HEIGHT)
      .justifyContent(FlexAlign.Center)
      .padding({ left: HwSpace.lg, right: HwSpace.lg })
    }
  }

  @Builder
  infoDeviceRow(entry: InfoDeviceEntry) {
    MaterialCard({
      cardDirection: FlexDirection.Row,
      cardSpace: 12,
      cardPadding: HwSpace.md,
      cardRadius: HwRadius.control,
      cardOnClick: (): void => {
        this.openDeviceFromSheet(entry.did);
      }
    }) {
      Column({ space: 2 }) {
        Text(entry.name)
          .fontFamily(this.appFontFamily(entry.name))
          .fontWeight(this.appFontWeight())
          .fontSize(15)
          .fontColor(HwColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (entry.roomName.length > 0) {
          Text(entry.roomName)
            .fontFamily(this.appFontFamily(entry.roomName))
            .fontWeight(this.appFontWeight())
            .fontSize(12)
            .fontColor(HwColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text(entry.valueText)
        .fontFamily(this.appFontFamily(entry.valueText))
        .fontWeight(this.appFontWeight())
        .fontSize(15)
        .fontColor(HwColor.primary)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([HwColor.textSecondary])
    }
  }

  @Builder
  temperatureDeviceSheet() {
    MaterialSheetPanel() {
      Column({ space: 0 }) {
        Row({ space: 12 }) {
          Text(`提供温度的设备（${this.temperatureDevices.length}）`)
            .fontFamily(this.appFontFamily(`提供温度的设备（${this.temperatureDevices.length}）`))
            .fontWeight(this.appFontWeight())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 36,
            iconSize: 18,
            onAction: () => {
              this.showTemperatureSheet = false;
            }
          })
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({ left: HwSpace.lg, right: HwSpace.lg })

        Column({ space: 10 }) {
          if (this.temperatureDevices.length === 0) {
            Text('暂无提供温度的设备')
              .fontFamily(this.appFontFamily('暂无提供温度的设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(14)
              .fontColor(HwColor.textSecondary)
              .padding({ top: 12, bottom: 12 })
          }
          ForEach(this.temperatureDevices, (entry: InfoDeviceEntry) => {
            this.infoDeviceRow(entry)
          }, (entry: InfoDeviceEntry) => entry.did)
        }
        .width('100%')
        .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
        .margin({ top: 12 })
      }
      .width('100%')
    }
  }

  @Builder
  humidityDeviceSheet() {
    MaterialSheetPanel() {
      Column({ space: 0 }) {
        Row({ space: 12 }) {
          Text(`提供湿度的设备（${this.humidityDevices.length}）`)
            .fontFamily(this.appFontFamily(`提供湿度的设备（${this.humidityDevices.length}）`))
            .fontWeight(this.appFontWeight())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 36,
            iconSize: 18,
            onAction: () => {
              this.showHumiditySheet = false;
            }
          })
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({ left: HwSpace.lg, right: HwSpace.lg })

        Column({ space: 10 }) {
          if (this.humidityDevices.length === 0) {
            Text('暂无提供湿度的设备')
              .fontFamily(this.appFontFamily('暂无提供湿度的设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(14)
              .fontColor(HwColor.textSecondary)
              .padding({ top: 12, bottom: 12 })
          }
          ForEach(this.humidityDevices, (entry: InfoDeviceEntry) => {
            this.infoDeviceRow(entry)
          }, (entry: InfoDeviceEntry) => entry.did)
        }
        .width('100%')
        .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
        .margin({ top: 12 })
      }
      .width('100%')
    }
  }

  @Builder
  pm25DeviceSheet() {
    MaterialSheetPanel() {
      Column({ space: 0 }) {
        Row({ space: 12 }) {
          Text(`提供PM2.5的设备（${this.pm25Devices.length}）`)
            .fontFamily(this.appFontFamily(`提供PM2.5的设备（${this.pm25Devices.length}）`))
            .fontWeight(this.appFontWeight())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 36,
            iconSize: 18,
            onAction: () => {
              this.showPm25Sheet = false;
            }
          })
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({ left: HwSpace.lg, right: HwSpace.lg })

        Column({ space: 10 }) {
          if (this.pm25Devices.length === 0) {
            Text('暂无提供PM2.5的设备')
              .fontFamily(this.appFontFamily('暂无提供PM2.5的设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(14)
              .fontColor(HwColor.textSecondary)
              .padding({ top: 12, bottom: 12 })
          }
          ForEach(this.pm25Devices, (entry: InfoDeviceEntry) => {
            this.infoDeviceRow(entry)
          }, (entry: InfoDeviceEntry) => entry.did)
        }
        .width('100%')
        .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
        .margin({ top: 12 })
      }
      .width('100%')
    }
  }

  @Builder
  onDeviceSheet() {
    MaterialSheetPanel() {
      Column({ space: 0 }) {
        Row({ space: 12 }) {
          Text(`开启中的设备（${this.onDevices.length}）`)
            .fontFamily(this.appFontFamily(`开启中的设备（${this.onDevices.length}）`))
            .fontWeight(this.appFontWeight())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 36,
            iconSize: 18,
            onAction: () => {
              this.showOnSheet = false;
            }
          })
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({ left: HwSpace.lg, right: HwSpace.lg })

        Column({ space: 10 }) {
          if (this.onDevices.length === 0) {
            Text('当前没有开启中的设备')
              .fontFamily(this.appFontFamily('当前没有开启中的设备'))
              .fontWeight(this.appFontWeight())
              .fontSize(14)
              .fontColor(HwColor.textSecondary)
              .padding({ top: 12, bottom: 12 })
          }
          ForEach(this.onDevices, (entry: InfoDeviceEntry) => {
            this.infoDeviceRow(entry)
          }, (entry: InfoDeviceEntry) => entry.did)
        }
        .width('100%')
        .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
        .margin({ top: 12 })
      }
      .width('100%')
    }
  }

  @Builder
  excludeDeviceRow(device: XiaomiDevice) {
    MaterialCard({
      cardDirection: FlexDirection.Row,
      cardSpace: 12,
      cardPadding: HwSpace.md,
      cardRadius: HwRadius.control,
      cardOnClick: (): void => {
        this.setDeviceExcluded(device.did, !this.isDeviceExcluded(device.did));
      }
    }) {
      Column({ space: 2 }) {
        Text(this.homeDisplayName(device))
          .fontFamily(this.appFontFamily(this.homeDisplayName(device)))
          .fontWeight(this.appFontWeight())
          .fontSize(15)
          .fontColor(HwColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (device.roomName.length > 0) {
          Text(device.roomName)
            .fontFamily(this.appFontFamily(device.roomName))
            .fontWeight(this.appFontWeight())
            .fontSize(12)
            .fontColor(HwColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Checkbox()
        .select(this.isDeviceExcluded(device.did))
        .selectedColor(this.accentOrPrimary())
        .onChange((checked: boolean) => {
          this.setDeviceExcluded(device.did, checked);
        })
    }
  }

  @Builder
  excludeDeviceSheet() {
    MaterialSheetPanel() {
      Column({ space: 0 }) {
        Row({ space: 12 }) {
          Text('信息页排除设备')
            .fontFamily(this.appFontFamily('信息页排除设备'))
            .fontWeight(this.appFontWeight())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 36,
            iconSize: 18,
            onAction: () => {
              this.showExcludeSheet = false;
            }
          })
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({ left: HwSpace.lg, right: HwSpace.lg })

        Text('勾选后该设备的数据不再计入信息页')
          .fontFamily(this.appFontFamily('勾选后该设备的数据不再计入信息页'))
          .fontWeight(this.appFontWeight())
          .fontSize(12)
          .fontColor(HwColor.textSecondary)
          .width('100%')
          .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 8 })

        if (this.devices.length === 0) {
          Text('暂无设备')
            .fontFamily(this.appFontFamily('暂无设备'))
            .fontWeight(this.appFontWeight())
            .fontSize(14)
            .fontColor(HwColor.textSecondary)
            .padding({ top: 24, bottom: 24 })
        } else {
          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.devices, (device: XiaomiDevice) => {
                this.excludeDeviceRow(device)
              }, (device: XiaomiDevice) => `${device.did}_${this.accentColor}`)
            }
            .width('100%')
            .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
            .margin({ top: 12 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
    }
  }

  /**
   * 改名 sheet。
   * 米家云端不提供改名接口，所以这里改的是本地显示名覆盖，
   * 用「恢复云端名称」把覆盖清掉，而不是把云端名写回去。
   */
  @Builder
  renameDeviceSheet() {
    Column({ space: 0 }) {
      Row({ space: 12 }) {
        Text('设备重命名')
          .fontFamily(this.appFontFamily('设备重命名'))
          .fontWeight(this.appFontWeight())
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(HwColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        IconCircleButton({
          symbol: $r('sys.symbol.xmark'),
          buttonSize: 36,
          iconSize: 18,
          onAction: (): void => {
            this.showRenameSheet = false;
          }
        })
      }
      .width('100%')
      .height(56)
      .alignItems(VerticalAlign.Center)
      .padding({ left: HwSpace.lg, right: HwSpace.lg })

      Scroll() {
        Column({ space: HwSpace.md }) {
          MaterialCard({
            cardRadius: HwRadius.card,
            cardSpace: HwSpace.sm,
            cardPadding: HwSpace.lg,
            cardAlignItems: ItemAlign.Start
          }) {
            Text('设备名称')
              .fontFamily(this.appFontFamily('设备名称'))
              .fontWeight(this.appFontWeight())
              .fontSize(13)
              .fontColor(HwColor.textSecondary)
            TextInput({ text: this.renameValue, placeholder: '输入新的设备名称' })
              .width('100%')
              .height(44)
              .fontSize(15)
              .fontFamily(this.appFontFamily('输入新的设备名称'))
              .fontColor(HwColor.textPrimary)
              .placeholderColor(HwColor.textSecondary)
              .backgroundColor(Color.Transparent)
              .padding(0)
              .caretColor(HwColor.primary)
              .onChange((value: string) => {
                this.renameValue = value;
              })
            Text('仅在本机生效，不会修改米家云端名称')
              .fontFamily(this.appFontFamily('仅在本机生效，不会修改米家云端名称'))
              .fontWeight(this.appFontWeight())
              .fontSize(12)
              .fontColor(HwColor.textSecondary)
          }

          Row({ space: HwSpace.sm }) {
            Button('恢复云端名称')
              .layoutWeight(1)
              .height(46)
              .fontSize(15)
              .backgroundColor(resolvePageBackground(this.isDarkMode, this.pageBackground))
              .fontColor(HwColor.textPrimary)
              .onClick(() => {
                this.resetDeviceRename();
              })
            Button('保存')
              .layoutWeight(1)
              .height(46)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(HwColor.primary)
              .fontColor(onAccentColor(this.accent()))
              .onClick(() => {
                this.saveDeviceRename();
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
        .margin({ top: 12 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  favoriteDeviceRow(device: XiaomiDevice) {
    MaterialCard({
      cardRadius: HwRadius.card,
      cardDirection: FlexDirection.Row,
      cardSpace: HwSpace.sm,
      cardPadding: HwSpace.md,
      cardAlignItems: ItemAlign.Center
    }) {
      Column({ space: 2 }) {
        Text(this.homeDisplayName(device))
          .fontFamily(this.appFontFamily(this.homeDisplayName(device)))
          .fontWeight(this.appFontWeight())
          .fontSize(15)
          .fontColor(HwColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.deviceLocation(device))
          .fontFamily(this.appFontFamily(this.deviceLocation(device)))
          .fontWeight(this.appFontWeight())
          .fontSize(12)
          .fontColor(HwColor.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      IconCircleButton({
        symbol: $r('sys.symbol.star_fill'),
        buttonSize: 34,
        iconSize: 17,
        tint: '#F0A020',
        onAction: (): void => {
          this.toggleDeviceFavorite(device.did);
        }
      })
    }
  }

  /** 置顶管理：只列已置顶设备，取消后立即从本表消失，方便一次清干净 */
  @Builder
  favoriteDeviceSheet() {
    MaterialSheetPanel() {
      Column({ space: 0 }) {
        Row({ space: 12 }) {
          Text(`已置顶设备（${this.favoriteDevices.length}）`)
            .fontFamily(this.appFontFamily(`已置顶设备（${this.favoriteDevices.length}）`))
            .fontWeight(this.appFontWeight())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 36,
            iconSize: 18,
            onAction: (): void => {
              this.showFavoriteSheet = false;
            }
          })
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({ left: HwSpace.lg, right: HwSpace.lg })

        Text('置顶设备始终排在首页列表最前，不受排序模式影响')
          .fontFamily(this.appFontFamily('置顶设备始终排在首页列表最前，不受排序模式影响'))
          .fontWeight(this.appFontWeight())
          .fontSize(12)
          .fontColor(HwColor.textSecondary)
          .width('100%')
          .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 8 })

        if (this.favoriteDevices.length === 0) {
          Text('还没有置顶设备，长按首页设备卡片即可置顶')
            .fontFamily(this.appFontFamily('还没有置顶设备，长按首页设备卡片即可置顶'))
            .fontWeight(this.appFontWeight())
            .fontSize(14)
            .fontColor(HwColor.textSecondary)
            .padding({ top: 24, bottom: 24 })
        } else {
          Scroll() {
            Column({ space: 10 }) {
              ForEach(this.favoriteDeviceList(), (device: XiaomiDevice) => {
                this.favoriteDeviceRow(device)
              }, (device: XiaomiDevice) => `${device.did}_${this.accentColor}`)
            }
            .width('100%')
            .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
            .margin({ top: 12 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  familyHomeRow(home: XiaomiHome, selected: boolean) {    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(home.name)
          .fontFamily(this.appFontFamily(home.name))
          .fontWeight(this.appFontWeight())
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(HwColor.textPrimary)
        Text(`${home.roomList.length} 个房间`)
          .fontFamily(this.appFontFamily(`${home.roomList.length} 个房间`))
          .fontWeight(this.appFontWeight())
          .fontSize(13)
          .fontColor(HwColor.textSecondary)
      }
      .alignItems(HorizontalAlign.Start)
      Blank()
      if (selected) {
        Text('当前')
          .fontFamily(this.appFontFamily('当前'))
          .fontWeight(this.appFontWeight())
          .fontSize(12)
          .fontColor(HwColor.primary)
      }
    }
    .width('100%')
    .padding(HwSpace.lg)
    .borderRadius(HwRadius.card)
    .backgroundColor(HwColor.surface)
    .border({
      width: selected ? 1 : 0,
      color: selected ? HwColor.primary : '#00000000'
    })
    .onClick(() => {
      this.selectHomeFromSheet(home);
    })
  }

  @Builder
  familySelectSheet() {
    MaterialSheetPanel() {
      Column({ space: 0 }) {
        Row({ space: 12 }) {
          Text('选择家庭')
            .fontFamily(this.appFontFamily('选择家庭'))
            .fontWeight(this.appFontWeight())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(HwColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          IconCircleButton({
            symbol: $r('sys.symbol.xmark'),
            buttonSize: 36,
            iconSize: 18,
            onAction: () => {
              this.showFamilySheet = false;
            }
          })
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({ left: HwSpace.lg, right: HwSpace.lg })

        if (this.homes.length === 0) {
          Text('暂无家庭，请先下拉刷新')
            .fontFamily(this.appFontFamily('暂无家庭，请先下拉刷新'))
            .fontWeight(this.appFontWeight())
            .fontSize(14)
            .fontColor(HwColor.textSecondary)
            .padding({ top: 24, bottom: 24 })
        } else {
          Scroll() {
            Column({ space: 10 }) {
              MaterialCard({
                cardDirection: FlexDirection.Row,
                cardSpace: 10,
                cardPadding: HwSpace.lg,
                cardRadius: HwRadius.card,
                // 「全部家庭」被选中时用主色描边标记当前项
                cardBorderWidth: this.selectedHomeId === ALL_HOMES_ID ? 1 : 0,
                cardBorderColor: this.selectedHomeId === ALL_HOMES_ID ? HwColor.primary : '#00000000',
                cardOnClick: (): void => {
                  this.selectAllHomesFromSheet();
                }
              }) {
                Column({ space: 4 }) {
                  Text(ALL_HOMES_NAME)
                    .fontFamily(this.appFontFamily(ALL_HOMES_NAME))
                    .fontWeight(this.appFontWeight())
                    .fontSize(17)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(HwColor.textPrimary)
                  Text('显示账号下所有家庭的所有设备')
                    .fontFamily(this.appFontFamily('显示账号下所有家庭的所有设备'))
                    .fontWeight(this.appFontWeight())
                    .fontSize(13)
                    .fontColor(HwColor.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                Blank()
                if (this.selectedHomeId === ALL_HOMES_ID) {
                  Text('当前')
                    .fontFamily(this.appFontFamily('当前'))
                    .fontWeight(this.appFontWeight())
                    .fontSize(12)
                    .fontColor(HwColor.primary)
                }
              }

              ForEach(this.homes, (home: XiaomiHome) => {
                this.familyHomeRow(home, this.selectedHomeId === home.homeId)
              }, (home: XiaomiHome) => home.homeId)
            }
            .width('100%')
            .padding({ left: HwSpace.lg, right: HwSpace.lg, bottom: 24 })
            .margin({ top: 12 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  infoTabContent() {
    Column({ space: 14 }) {
      Blank().height(this.isWideScreen ? 12 : this.topOffset())

      if (this.infoLoading) {
        LoadingProgress()
          .width(64)
          .height(64)
      }
      if (this.infoError.length > 0) {
        Text(this.infoError)
          .fontFamily(this.appFontFamily(this.infoError))
          .fontWeight(this.appFontWeight())
          .fontSize(14)
          .fontColor(HwColor.danger)
      }
      if (!this.infoLoading && this.infoError.length === 0 && this.infoDeviceCount === 0) {
        Text('当前家庭暂无可用设备数据')
          .fontFamily(this.appFontFamily('当前家庭暂无可用设备数据'))
          .fontWeight(this.appFontWeight())
          .fontSize(14)
          .fontColor(HwColor.textSecondary)
      }

      // sheet 挂在外层 Column；点击走卡片自己的 cardOnClick（外壳会吞掉外层 onClick）
      Column() {
        this.infoMetricCard({
          title: '温度',
          rangeText: this.temperatureRangeText,
          moreText: this.temperatureMoreText,
          action: (): void => {
            this.showTemperatureSheet = true;
          }
        })
      }
      .width('100%')
      .bindSheet($$this.showTemperatureSheet, this.temperatureDeviceSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: false,
        backgroundColor: Color.Transparent,
        blurStyle: sheetBlurStyle(),
      })

      // sheet 挂在外层 Column；点击走卡片自己的 cardOnClick（外壳会吞掉外层 onClick）
      Column() {
        this.infoMetricCard({
          title: '湿度',
          rangeText: this.humidityRangeText,
          moreText: this.humidityMoreText,
          action: (): void => {
            this.showHumiditySheet = true;
          }
        })
      }
      .width('100%')
      .bindSheet($$this.showHumiditySheet, this.humidityDeviceSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: false,
        backgroundColor: Color.Transparent,
        blurStyle: sheetBlurStyle(),
      })

      // sheet 挂在外层 Column；点击走卡片自己的 cardOnClick（外壳会吞掉外层 onClick）
      Column() {
        this.infoMetricCard({
          title: 'PM2.5',
          rangeText: this.pm25RangeText,
          moreText: this.pm25MoreText,
          action: (): void => {
            this.showPm25Sheet = true;
          }
        })
      }
      .width('100%')
      .bindSheet($$this.showPm25Sheet, this.pm25DeviceSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: false,
        backgroundColor: Color.Transparent,
        blurStyle: sheetBlurStyle(),
      })

      // sheet 挂在外层 Column；点击走卡片自己的 cardOnClick（外壳会吞掉外层 onClick）
      Column() {
        this.infoMetricCard({
          title: '开启中',
          rangeText: `${this.onDeviceCount} 台`,
          moreText: '',
          action: (): void => {
            this.showOnSheet = true;
          }
        })
      }
      .width('100%')
      .bindSheet($$this.showOnSheet, this.onDeviceSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: false,
        backgroundColor: Color.Transparent,
        blurStyle: sheetBlurStyle(),
      })

      Blank()
        .height(this.isWideScreen ? 24 : BOTTOM_BAR_HEIGHT + BOTTOM_BAR_MARGIN + this.navigationBarHeight + 24)
    }
    .width('100%')
    .constraintSize({
      maxWidth: this.isWideScreen ? MAX_CONTENT_WIDTH : '100%'
    })
    .padding({ left: 20, right: 20 })
  }

  @Builder
  homePane() {
    Column() {
      if (this.isWideScreen) {
        this.tabHeader()
      }
      Scroll(this.homeScroller) {
        this.homeTabContent()
      }
      .width('100%')
      // 不再同时设 height('100%') 与 layoutWeight(1)：两套尺寸来源互相冲突，
      // 交给 layoutWeight 填满 Column 的剩余空间即可（对齐 CLink 的 Scroll 结构）。
      .align(this.cardsFromTop ? Alignment.Top : Alignment.Center)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(this.isWearable ? 1 : 0)
  }

  @Builder
  infoPane() {
    Column() {
      if (this.isWideScreen) {
        this.tabHeader()
      }
      Scroll(this.infoScroller) {
        this.infoTabContent()
      }
      .width('100%')
      .layoutWeight(1)
      .align(this.cardsFromTop ? Alignment.Top : Alignment.Center)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(this.isWearable ? 1 : 0)
  }

  @Builder
  minePane() {
    Column() {
      if (this.isWideScreen) {
        this.tabHeader()
      }
      Scroll(this.mineScroller) {
        this.mineTabContent()
      }
      .width('100%')
      // 不再同时设 height('100%') 与 layoutWeight(1)：两套尺寸来源互相冲突，
      // 交给 layoutWeight 填满 Column 的剩余空间即可（对齐 CLink 的 Scroll 结构）。
      .align(this.cardsFromTop ? Alignment.Top : Alignment.Center)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(this.isWearable ? 1 : 0)
  }

  @Builder
  wearableTabButton(index: number) {
    Column({ space: 3 }) {
      this.tabIcon(index)
      Text(this.tabLabel(index))
        .fontSize(11)
        .fontColor(this.activeTab === index ? HwColor.primary : HwColor.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .height(52)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.onTabChanged(index);
    })
  }

  @Builder
  wearableContent() {
    Column() {
      if (this.activeTab === 0) {
        this.homePane()
      } else if (this.activeTab === this.messagesTabIndex()) {
        this.messagesPane()
      } else {
        this.minePane()
      }
      Row() {
        this.wearableTabButton(0)
        this.wearableTabButton(1)
        this.wearableTabButton(2)
      }
      .width('100%')
      .height(56)
      .padding({ left: 8, right: 8, bottom: this.navigationBarHeight })
      .backgroundColor('#CCFFFFFF')
    }
    .width('100%')
    .height('100%')
    .layoutWeight(this.isWearable ? 1 : 0)
  }

  /**
   * 当前主题色。
   *
   * 为什么读 this.accentColor 而不是直接用 HwColor.primary：
   * HwColor 是模块级对象，改属性不会让页面重建；只有表达式引用了
   * @StorageProp('accentColor') 才会建立依赖，切色时页面重新求值、取到新色。
   * 直接把 HwColor.primary 写在 .backgroundColor() 里会停留在旧色。
   */
  private accent(): string {
    return this.accentColor.length > 0 ? this.accentColor : HwColor.primary;
  }

  /**
   * 底部 HdsTab 悬浮栏的流光颜色。
   *
   * 这个光由 HdsTabs 自己画（`barFloatingStyle.lightColor`），不归我们的材质管，
   * 所以必须单独下发一次；关掉「主题色流光」时回到系统默认的白光。
   */
  private tabLightColor(): ResourceColor {
    const light = pressLightColor(this.pressGlowSwitch, this.accentColor);
    return light.length > 0 ? light : Color.White;
  }

  /**
   * Tab 切换（绑定 HdsTabs.onChange，切换动画结束后触发）。
   *
   * 下标：0 首页 / 1 消息 / 2 信息 / 3 我的（穿戴设备无信息页：0 首页 / 1 消息 / 2 我的）。
   *
   * 三处写法都是刻意的，对照 CLink 的同类实现：
   *
   * 1. **只在 onChange 里改 activeTab，不挂 onSelected。**
   *    `HdsTabs({ index: this.activeTab })` 是受控属性，而官方文档写明
   *    「构造的状态变量被动态修改」本身就会再触发一次切换。在动画**开始时**
   *    （onSelected）改它，会让目标页在动画中途重新布局，紧随其后的滚动指令被丢弃。
   *    CLink 完全不挂 onSelected，这是它与本仓库最大的差异。
   * 2. **先切状态、再复位滚动**，顺序与 CLink 一致。
   * 3. **同步复位、一次复位全部四个 Scroller**：不依赖「当前哪个 pane 已完成布局」，
   *    也不用延时。CLink 就是这么做的；延时一帧反而正好落在重新布局之后。
   */
  private onTabChanged(index: number): void {
    FeedbackLogService.recordOperation('UI', `切换标签 ${index}`);
    this.activeTab = index;
    this.resetPaneScrolls();
    if (this.isWearable) {
      if (index === 1) {
        // 进消息页才拉消息，避免首屏多打一次云端接口
        this.loadCloudMessages();
      }
      if (index === 2) {
        this.loadData(true, true);
        this.loadAccount();
      }
      return;
    }
    if (index === 1) {
      this.loadCloudMessages();
    }
    if (index === 2) {
      this.refreshInfoOnEnter();
      this.startInfoRefreshTimer();
    } else {
      this.stopInfoRefreshTimer();
    }
    if (index === 3) {
      this.loadData(true, true);
      this.loadAccount();
    }
  }

  /**
   * 把四个 pane 的滚动位置一起复位到顶部。
   *
   * 逐个独立 try/catch：尚未挂载的 pane 调用 scrollEdge 会抛异常，属正常情况，
   * 不应影响其余几个 —— CLink 也是这么写的。
   */
  private resetPaneScrolls(): void {
    const scrollers: Scroller[] = [
      this.homeScroller, this.messageScroller, this.infoScroller, this.mineScroller
    ];
    for (let i = 0; i < scrollers.length; i++) {
      try {
        scrollers[i].scrollEdge(Edge.Top);
      } catch (err) {
      }
    }
  }

  build() {
    HdsNavigation(this.pageInfos) {
      Stack({ alignContent: Alignment.TopStart }) {
        // 主题色依赖：切色时让整页重新求值（零尺寸，不参与布局）
        AccentColorSentinel()
        AppBackground()

        if (this.isWideScreen) {
          HdsTabs({
            controller: this.tabsController,
            index: this.activeTab
          }) {
            TabContent() { this.homePane() }.tabBar(this.tabItem(0))
            TabContent() { this.messagesPane() }.tabBar(this.tabItem(1))
            TabContent() { this.infoPane() }.tabBar(this.tabItem(2))
            TabContent() { this.minePane() }.tabBar(this.tabItem(3))
          }
          .width('100%')
          .height('100%')
          .barPosition(BarPosition.Start)
          .vertical(true)
          .barWidth(this.sideBarWidth)
          .barHeight('100%')
          .barOverlap(false)
          .scrollable(false)
          .animationDuration(this.homeSmoothSwitch ? 300 : 0)
          // 刻意不挂 onSelected：`index: this.activeTab` 是受控属性，
          // 在动画开始时改它会让 HdsTabs 再触发一次切换、目标页重新布局，
          // 滚动指令随之被丢弃。详见 onTabChanged 的说明。
          .onChange((index: number) => {
            this.onTabChanged(index);
          })

          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width(1)
              .height('100%')
              .backgroundColor('#14000000')
          }
          .width(12)
          .height('100%')
          .position({ x: this.sideBarWidth - 6, y: 0 })
          .backgroundColor(this.dragHovered ? '#0A000000' : Color.Transparent)
          .onHover((isHover: boolean) => {
            this.dragHovered = isHover;
          })
          .gesture(
            PanGesture({ fingers: 1, direction: PanDirection.Horizontal })
              .onActionStart(() => {
                this.dragStartWidth = this.sideBarWidth;
              })
              .onActionUpdate((event: GestureEvent) => {
                const maxWidth: number = Math.min(this.screenWidthVp * 0.4, SIDE_BAR_WIDTH_MAX);
                this.sideBarWidth = Math.max(SIDE_BAR_WIDTH_MIN,
                  Math.min(this.dragStartWidth + event.offsetX, maxWidth));
              })
          )
        } else if (this.isWearable) {
          this.wearableContent()
        } else {
          HdsTabs({
            controller: this.tabsController,
            index: this.activeTab
          }) {
            TabContent() { this.homePane() }.tabBar(this.tabBarStyle(0))
            TabContent() { this.messagesPane() }.tabBar(this.tabBarStyle(1))
            TabContent() { this.infoPane() }.tabBar(this.tabBarStyle(2))
            TabContent() { this.minePane() }.tabBar(this.tabBarStyle(3))
          }
          .width('100%')
          .height('100%')
          .barPosition(BarPosition.End)
          .barOverlap(true)
          .scrollable(false)
          .animationDuration(this.homeSmoothSwitch ? 300 : 0)
          // 刻意不挂 onSelected：`index: this.activeTab` 是受控属性，
          // 在动画开始时改它会让 HdsTabs 再触发一次切换、目标页重新布局，
          // 滚动指令随之被丢弃。详见 onTabChanged 的说明。
          .onChange((index: number) => {
            this.onTabChanged(index);
          })
          .barFloatingStyle({
            barBottomMargin: BOTTOM_BAR_MARGIN + this.navigationBarHeight,
            barSideMargin: 16,
            gradientMask: {
              maskColor: '#00000000',
              maskHeight: 1
            },
            systemMaterialEffect: {
              materialType: hdsMaterial.MaterialType.ADAPTIVE,
              materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
            },
            lightColor: this.tabLightColor()
          })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .clip(this.isWearable)
      .borderRadius(this.isWearable ? '50%' : 0)
      .bindSheet($$this.showFamilySheet, this.familySelectSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: false,
        backgroundColor: Color.Transparent,
        blurStyle: sheetBlurStyle(),
      })
      .bindSheet($$this.showExcludeSheet, this.excludeDeviceSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: false,
        backgroundColor: Color.Transparent,
        blurStyle: sheetBlurStyle(),
        onDisappear: () => {
          this.refreshInfoOnEnter();
        }
      })
      .bindSheet($$this.showFavoriteSheet, this.favoriteDeviceSheet(), {
        height: SheetSize.MEDIUM,
        dragBar: true,
        showClose: false,
        backgroundColor: Color.Transparent,
        blurStyle: sheetBlurStyle()
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(resolvePageBackground(this.isDarkMode, this.pageBackground))
    .mode(this.isLargeScreen && !this.pcLayoutEnabled && this.autoMultiColumn ? NavigationMode.Auto : NavigationMode.Stack)
    .titleBar({
      avoidLayoutSafeArea: true,
      style: {
        scrollEffectOpts: {
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.GRADIENT_BLUR
        },
        /**
         * 标题栏沉浸光感（HDS 官方入口，6.1.0(23)+），与底部悬浮页签用同一套系统材质。
         *
         * 标题栏右上角那两个圆形按钮是**系统按这套样式绘制**的菜单项：菜单项本身只接受
         * icon / label / action，挂不了自定义材质，所以「按钮适配沉浸光感」只能在这里下发。
         * 宽屏走自绘顶栏（tabHeader），那里的按钮是 IconCircleButton，本身就带材质。
         */
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.ADAPTIVE,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        }
      },
      content: {
        title: {
          mainTitle: this.pageTitle(),
          subTitle: this.activeTab === this.infoTabIndex() && this.selectedHomeName.length > 0
            ? this.selectedHomeName
            : undefined
        },
        // 首页顶栏两个按钮：切换家庭 + 刷新（与宽屏自绘顶栏 tabHeader 的动作保持一致）
        menu: this.activeTab === 0 ? {
          value: [
            {
              content: {
                label: '切换家庭',
                icon: $r('sys.symbol.arrow_left_arrow_right'),
                action: () => {
                  this.openFamilySelectPage();
                }
              }
            },
            {
              content: {
                label: '刷新',
                icon: $r('sys.symbol.arrow_counterclockwise'),
                isEnabled: !this.loading,
                action: () => {
                  FeedbackLogService.recordOperation('UI', '刷新首页数据');
                  this.loadData(true);
                }
              }
            }
          ]
        } : this.activeTab === this.messagesTabIndex() ? {
          value: [
            {
              content: {
                label: '刷新消息',
                icon: $r('sys.symbol.arrow_counterclockwise'),
                isEnabled: !this.messageLoading,
                action: () => {
                  FeedbackLogService.recordOperation('UI', '刷新家庭消息');
                  this.loadCloudMessages();
                }
              }
            }
          ]
        } : this.activeTab === this.infoTabIndex() ? {
          value: [
            {
              content: {
                label: '刷新',
                icon: $r('sys.symbol.arrow_counterclockwise'),
                isEnabled: !this.infoLoading,
                action: () => {
                  FeedbackLogService.recordOperation('UI', '刷新信息页数据');
                  this.loadInfoData(false);
                }
              }
            }
          ]
        } : undefined
      }
    })
    .titleMode(HdsNavigationTitleMode.FREE)
    .hideTitleBar(this.isWideScreen)
    .hideBackButton(true)
    .hideToolBar(true, true)
    .bindToScrollable([this.homeScroller, this.mineScroller, this.infoScroller])
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
    .keyboardShortcut('R', [ModifierKey.CTRL], () => {
      FeedbackLogService.recordOperation('KEYBOARD', 'Ctrl+R 刷新当前页');
      this.refreshCurrentTab();
    })
    .keyboardShortcut(FunctionKey.ESC, [], () => {
      if (this.pageInfos.size() > 0) {
        this.pageInfos.pop();
      }
    })
  }
}
