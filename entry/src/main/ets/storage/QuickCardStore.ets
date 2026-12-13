/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * Copyright (C) 2026 miharmony 项目开发者
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import { isLightDeviceText } from '../utils/DeviceSymbol';
import { AppSettingsStore } from './AppSettingsStore';

/** 卡片类型。每种类型对应一张卡片页面和 form_config.json 里的一条配置 */
export class CardKind {
  /** 快捷开关卡 1×2：一行显示一台设备 */
  static readonly QUICK: string = 'quick';
  /** 设备开关卡 2×2：一台设备，带电源按钮 */
  static readonly DEVICE: string = 'device';
  /** 全部设备卡 2×4：全部开关加 4 台设备 */
  static readonly ALL: string = 'all';
  /** 设备网格卡 4×4：全部开关加最多 11 台设备 */
  static readonly GRID: string = 'grid';
  /** 环境卡 2×2：温度、湿度、空气质量 */
  static readonly ENV: string = 'env';
}

/** 一张卡片对应的配置：在 form_config.json 里的名称、规格尺寸，以及在应用里显示的说明 */
export class CardFormInfo {
  /** form_config.json 里的 name */
  name: string = '';
  kind: string = CardKind.QUICK;
  /** 规格尺寸，取值与系统的卡片尺寸枚举一致：1 = 1×2，2 = 2×2，3 = 2×4，4 = 4×4 */
  dimension: number = 1;
  /** 应用里显示的名称 */
  label: string = '';
  /** 应用里显示的尺寸 */
  size: string = '';
  /** 应用里显示的一句话说明 */
  desc: string = '';
}

/** 应用提供的全部卡片 */
/** 应用提供的全部卡片。每次调用重新生成一份，避免在模块加载时执行代码 */
export function cardForms(): CardFormInfo[] {
  const quick = new CardFormInfo();
  quick.name = 'quick_switch';
  quick.kind = CardKind.QUICK;
  quick.dimension = 1;
  quick.label = '快捷开关';
  quick.size = '1×2';
  quick.desc = '一行显示一台设备，点开关直接控制';
  const device = new CardFormInfo();
  device.name = 'device_switch';
  device.kind = CardKind.DEVICE;
  device.dimension = 2;
  device.label = '设备开关';
  device.size = '2×2';
  device.desc = '一台设备，带电源按钮和状态';
  const all = new CardFormInfo();
  all.name = 'all_devices';
  all.kind = CardKind.ALL;
  all.dimension = 3;
  all.label = '全部设备';
  all.size = '2×4';
  all.desc = '全部开关，加 4 台常用设备';
  const grid = new CardFormInfo();
  grid.name = 'device_grid';
  grid.kind = CardKind.GRID;
  grid.dimension = 4;
  grid.label = '设备网格';
  grid.size = '4×4';
  grid.desc = '全部开关，加最多 11 台设备';
  const env = new CardFormInfo();
  env.name = 'environment';
  env.kind = CardKind.ENV;
  env.dimension = 2;
  env.label = '室内环境';
  env.size = '2×2';
  env.desc = '温度、湿度和空气质量';
  return [quick, device, all, grid, env];
}

export function cardFormByName(name: string): CardFormInfo {
  const forms = cardForms();
  for (let i = 0; i < forms.length; i++) {
    if (forms[i].name === name) {
      return forms[i];
    }
  }
  return forms[0];
}

/** 这类卡片是否显示单独的一台设备（需要在应用里选设备） */
export function cardKindNeedsDevice(kind: string): boolean {
  return kind === CardKind.QUICK || kind === CardKind.DEVICE;
}

/**
 * 一张卡片绑定的设备。
 *
 * 只记录控制这台设备的开关所需的最少信息：设备编号、显示名称、电源属性的编号，
 * 以及卡片上显示用的色调和图标。不保存设备令牌，卡片统一通过云端控制设备。
 */
export class QuickCardBinding {
  /** 卡片类型，见 CardKind */
  kind: string = CardKind.QUICK;
  did: string = '';
  name: string = '';
  /** 电源属性所在服务的编号 */
  siid: number = 0;
  /** 电源属性的编号 */
  piid: number = 0;
  /** 开启时的色调：light / cool / fresh / tech / neutral */
  tone: string = 'neutral';
  /** 图标：light / cool / plug / fresh / tech / curtain / generic */
  icon: string = 'generic';
  /**
   * 显示多台设备的卡片自己选定的设备编号，按显示顺序排列。
   * 为空表示这张卡片没有单独选过，按应用发布的常用设备清单显示。
   */
  dids: string[] = [];
}

/** 卡片图标的资源名（与 resources/base/media 里的文件一一对应） */
export function cardIconFor(model: string, name: string): string {
  const text = `${model} ${name}`.toLowerCase();
  if (isLightDeviceText(text)) {
    return 'light';
  }
  if (text.includes('aircondition') || text.includes('air_condition') || text.includes('空调')) {
    return 'cool';
  }
  if (text.includes('curtain') || text.includes('窗帘')) {
    return 'curtain';
  }
  if (text.includes('humidifier') || text.includes('humid') || text.includes('加湿') ||
    text.includes('purifier') || text.includes('airfresh') || text.includes('净化') ||
    text.includes('fan') || text.includes('风扇')) {
    return 'fresh';
  }
  if (text.includes('camera') || text.includes('摄像') || text.includes('doorbell') ||
    text.includes('tv') || text.includes('projector') || text.includes('speaker') ||
    text.includes('音箱')) {
    return 'tech';
  }
  if (text.includes('socket') || text.includes('plug') || text.includes('插座') ||
    text.includes('switch')) {
    return 'plug';
  }
  return 'generic';
}

/** 卡片开启时的色调，与首页设备卡片的分类口径一致 */
export function cardToneFor(model: string, name: string): string {
  const icon = cardIconFor(model, name);
  if (icon === 'light') {
    return 'light';
  }
  if (icon === 'cool') {
    return 'cool';
  }
  if (icon === 'fresh') {
    return 'fresh';
  }
  if (icon === 'tech') {
    return 'tech';
  }
  return 'neutral';
}

/** 环境卡使用的一组环境数据；没有读到的项为 null */
export class EnvironmentData {
  /** 平均温度 */
  temperature: number | null = null;
  /** 温度的单位：°C 或 °F，与应用里的设置一致 */
  temperatureUnit: string = '°C';
  /** 平均湿度，百分比 */
  humidity: number | null = null;
  /** PM2.5 */
  pm25: number | null = null;
  /** 数据的采集时间（毫秒时间戳） */
  updatedAt: number = 0;
}

/**
 * 应用最近读到的设备开关状态，由应用发布给桌面卡片。
 *
 * 卡片服务刷新时，读取时间还不久的设备可以直接使用这里的状态，不必再联网。
 * 每台设备记录各自的读取时间：应用刷新某一台设备失败时，这台设备的时间仍是旧的，
 * 卡片服务会改为联网核对。
 */
export class CardStatesSnapshot {
  /** 已读到开关状态的设备：设备编号 → 是否开启 */
  on: Record<string, boolean> = {};
  /** 每台设备的读取时间（毫秒时间戳）：设备编号 → 时间 */
  readAt: Record<string, number> = {};
}

/** 环境卡读取环境数据所用的传感器：哪台设备的哪个属性 */
export class EnvironmentSensor {
  /** 读的是哪一项：temperature、humidity 或 pm25 */
  metric: string = 'temperature';
  did: string = '';
  siid: number = 0;
  piid: number = 0;
  /** 这个属性的单位，与应用「信息」页读到的一致 */
  unit: string = '';
}

/**
 * 桌面卡片的数据，保存在本机的设置存储里。
 *
 * 系统没有提供「应用直接带着数据添加卡片」的接口，卡片只能由用户在系统界面里添加。
 * 显示单台设备的卡片分三步：应用里先把选中的设备记为「待使用」；用户添加卡片时，
 * 卡片服务把「待使用」的设备绑定到这张卡片上；之后每张卡片按各自的绑定刷新。
 * 显示多台设备的卡片不绑定具体设备，使用应用发布的「常用设备清单」。
 */
export class QuickCardStore {
  private static readonly PENDING_KEY: string = 'quick_card_pending';
  private static readonly LAST_KEY: string = 'quick_card_last';
  private static readonly BINDING_PREFIX: string = 'quick_card_binding_';
  private static readonly GROUP_KEY: string = 'quick_card_group_devices';
  private static readonly ENV_KEY: string = 'quick_card_environment';
  private static readonly STATES_KEY: string = 'quick_card_states';
  private static readonly SENSORS_KEY: string = 'quick_card_environment_sensors';
  private static readonly ACTIVE_UNTIL_KEY: string = 'quick_card_active_until';
  private static readonly APP_FOREGROUND_KEY: string = 'quick_card_app_foreground';
  private static readonly FAST_PREFIX: string = 'quick_card_fast_';

  /** 记下用户在应用里选中的设备，等待下一张添加的卡片使用 */
  static setPending(binding: QuickCardBinding): void {
    const json = JSON.stringify(binding);
    AppSettingsStore.setString(QuickCardStore.PENDING_KEY, json);
    // 同时留作默认设备：用户没有重新选择就直接添加卡片时，沿用上一次选的设备
    AppSettingsStore.setString(QuickCardStore.LAST_KEY, json);
  }

  /** 取出「待使用」的设备并清空。没有待使用的设备时返回 null */
  static takePending(): QuickCardBinding | null {
    const binding = QuickCardStore.read(QuickCardStore.PENDING_KEY);
    if (binding !== null) {
      AppSettingsStore.delete(QuickCardStore.PENDING_KEY);
    }
    return binding;
  }

  /** 上一次在应用里选过的设备 */
  static lastBinding(): QuickCardBinding | null {
    return QuickCardStore.read(QuickCardStore.LAST_KEY);
  }

  static bind(formId: string, binding: QuickCardBinding): void {
    AppSettingsStore.setString(QuickCardStore.BINDING_PREFIX + formId, JSON.stringify(binding));
  }

  static bindingFor(formId: string): QuickCardBinding | null {
    return QuickCardStore.read(QuickCardStore.BINDING_PREFIX + formId);
  }

  /**
   * 一张卡片的类型。按这张卡片已保存的记录判断；还没有记录时按名称配置判断，
   * 两者都无法判断时按快捷开关卡处理。
   */
  static kindOf(formId: string, formName: string = ''): string {
    const binding = QuickCardStore.bindingFor(formId);
    if (binding !== null) {
      return binding.kind;
    }
    if (formName.length > 0) {
      return cardFormByName(formName).kind;
    }
    return CardKind.QUICK;
  }

  static unbind(formId: string): void {
    AppSettingsStore.delete(QuickCardStore.BINDING_PREFIX + formId);
  }

  // ---- 多设备卡片使用的常用设备清单 ----

  /** 应用发布「常用设备清单」：按首页的排列顺序，只含可以开关的设备 */
  static setGroupDevices(list: QuickCardBinding[]): void {
    const items: string[] = [];
    for (let i = 0; i < list.length; i++) {
      items.push(JSON.stringify(list[i]));
    }
    AppSettingsStore.setString(QuickCardStore.GROUP_KEY, JSON.stringify(items));
  }

  /** 读取「常用设备清单」；应用还没有发布过时返回空数组 */
  static groupDevices(): QuickCardBinding[] {
    const raw = AppSettingsStore.getString(QuickCardStore.GROUP_KEY, '');
    const list: QuickCardBinding[] = [];
    if (raw.length === 0) {
      return list;
    }
    try {
      const items = JSON.parse(raw) as string[];
      if (items instanceof Array) {
        for (let i = 0; i < items.length; i++) {
          const binding = QuickCardStore.parse(items[i]);
          if (binding !== null) {
            list.push(binding);
          }
        }
      }
    } catch (err) {
    }
    return list;
  }

  /** 「常用设备清单」当前保存的内容，用于判断清单是否发生变化 */
  static groupDevicesRaw(): string {
    return AppSettingsStore.getString(QuickCardStore.GROUP_KEY, '');
  }

  // ---- 环境卡使用的环境数据 ----

  static setEnvironment(data: EnvironmentData): void {
    AppSettingsStore.setString(QuickCardStore.ENV_KEY, JSON.stringify(data));
  }

  /** 环境数据当前保存的内容，用于判断数据是否发生变化 */
  static environmentRaw(): string {
    return AppSettingsStore.getString(QuickCardStore.ENV_KEY, '');
  }

  /** 读取环境数据；应用还没有发布过时返回 null */
  static environment(): EnvironmentData | null {
    const raw = AppSettingsStore.getString(QuickCardStore.ENV_KEY, '');
    if (raw.length === 0) {
      return null;
    }
    try {
      return JSON.parse(raw) as EnvironmentData;
    } catch (err) {
      return null;
    }
  }

  // ---- 应用读到的设备开关状态 ----

  /** 应用发布「设备开关状态」：每台设备是否开启，以及是什么时候读到的 */
  static setStates(snapshot: CardStatesSnapshot): void {
    AppSettingsStore.setString(QuickCardStore.STATES_KEY, JSON.stringify(snapshot));
  }

  /**
   * 应用不久前读到过的一台设备的开关状态。
   *
   * 返回 true / false 表示开 / 关。应用没有发布过这台设备，或者读取时间已经超过 maxAgeMs 时返回 null，
   * 这时卡片服务需要自己联网读取。
   */
  static freshState(did: string, maxAgeMs: number): boolean | null {
    const raw = AppSettingsStore.getString(QuickCardStore.STATES_KEY, '');
    if (raw.length === 0) {
      return null;
    }
    try {
      const snapshot = JSON.parse(raw) as CardStatesSnapshot;
      const on: boolean | undefined = snapshot.on[did];
      const readAt: number | undefined = snapshot.readAt[did];
      if (on === undefined || readAt === undefined || Date.now() - readAt > maxAgeMs) {
        return null;
      }
      return on;
    } catch (err) {
      return null;
    }
  }

  /**
   * 设备开关状态的内容（不含读取时间），用于判断状态是否发生了变化。
   * 设备编号先排序再拼接，同一份状态得到的字符串总是相同。
   */
  static statesSignature(snapshot: CardStatesSnapshot): string {
    const dids = Object.keys(snapshot.on);
    dids.sort();
    const parts: string[] = [];
    for (let i = 0; i < dids.length; i++) {
      parts.push(`${dids[i]}=${snapshot.on[dids[i]] ? 1 : 0}`);
    }
    return parts.join(';');
  }

  // ---- 快速刷新的活跃窗口 ----

  /**
   * 把「活跃窗口」的截止时间延长到 durationMs 之后；已经更晚时不提前。
   *
   * 点按卡片、添加卡片或应用刚退到后台时会开启这个窗口。窗口内，卡片服务每次刷新时
   * 会向系统申请一次 5 分钟后的刷新；窗口之外只保留系统每 30 分钟一次的常规刷新。
   */
  static extendActiveWindow(durationMs: number): void {
    const until = Date.now() + durationMs;
    if (until > QuickCardStore.activeUntil()) {
      AppSettingsStore.setNumber(QuickCardStore.ACTIVE_UNTIL_KEY, until);
    }
  }

  /**
   * 记录应用是否在前台。
   *
   * 应用在前台时会自己把变化推给卡片，这期间卡片不安排额外的刷新；
   * 应用退到后台后很快会被挂起，这段时间才需要卡片自己刷新得快一些。
   */
  static setAppInForeground(foreground: boolean): void {
    AppSettingsStore.setBoolean(QuickCardStore.APP_FOREGROUND_KEY, foreground);
  }

  /** 现在是否需要卡片较快地刷新：应用不在前台，并且还在活跃窗口内 */
  static isActive(): boolean {
    if (AppSettingsStore.getBoolean(QuickCardStore.APP_FOREGROUND_KEY, false)) {
      return false;
    }
    return Date.now() < QuickCardStore.activeUntil();
  }

  private static activeUntil(): number {
    return AppSettingsStore.getNumber(QuickCardStore.ACTIVE_UNTIL_KEY, 0);
  }

  /**
   * 为一张卡片申请一次快速刷新的名额；当天申请的次数达到 budget 时返回 false。
   *
   * 系统限制每张卡片每天的定时刷新次数，常规的定时刷新也要占用，所以快速刷新只占用其中一部分。
   * 已申请的次数带着日期保存，跨天后从 0 重新计算。
   */
  static takeFastRefresh(formId: string, budget: number): boolean {
    const stamp = QuickCardStore.todayStamp();
    const stored = AppSettingsStore.getNumber(QuickCardStore.FAST_PREFIX + formId, 0);
    const used = Math.floor(stored / 100) === stamp ? stored % 100 : 0;
    if (used >= budget) {
      return false;
    }
    AppSettingsStore.setNumber(QuickCardStore.FAST_PREFIX + formId, stamp * 100 + used + 1);
    return true;
  }

  /** 系统拒绝了快速刷新（通常是这张卡片今天的刷新次数已经用完）：当天不再申请 */
  static blockFastRefresh(formId: string): void {
    AppSettingsStore.setNumber(QuickCardStore.FAST_PREFIX + formId, QuickCardStore.todayStamp() * 100 + 99);
  }

  /** 卡片被移除后清掉它的记录 */
  static clearFastRefresh(formId: string): void {
    AppSettingsStore.delete(QuickCardStore.FAST_PREFIX + formId);
  }

  /** 本地的日期，写成 20261212 这样的数字。系统在每天 0 点重置卡片的刷新次数 */
  private static todayStamp(): number {
    const now = new Date();
    return now.getFullYear() * 10000 + (now.getMonth() + 1) * 100 + now.getDate();
  }

  // ---- 环境卡读取环境数据所用的传感器 ----

  /** 应用发布「环境数据来自哪些传感器」；内容与已保存的相同时不重复写入 */
  static setEnvironmentSensors(list: EnvironmentSensor[]): void {
    const raw = JSON.stringify(list);
    if (raw === AppSettingsStore.getString(QuickCardStore.SENSORS_KEY, '')) {
      return;
    }
    AppSettingsStore.setString(QuickCardStore.SENSORS_KEY, raw);
  }

  /** 读取传感器清单；应用还没有发布过时返回空数组 */
  static environmentSensors(): EnvironmentSensor[] {
    const raw = AppSettingsStore.getString(QuickCardStore.SENSORS_KEY, '');
    const list: EnvironmentSensor[] = [];
    if (raw.length === 0) {
      return list;
    }
    try {
      const items = JSON.parse(raw) as EnvironmentSensor[];
      if (items instanceof Array) {
        for (let i = 0; i < items.length; i++) {
          const item = items[i];
          if (item !== undefined && item !== null && typeof item.did === 'string' && item.did.length > 0) {
            const sensor = new EnvironmentSensor();
            sensor.metric = item.metric;
            sensor.did = item.did;
            sensor.siid = Number(item.siid);
            sensor.piid = Number(item.piid);
            sensor.unit = item.unit;
            list.push(sensor);
          }
        }
      }
    } catch (err) {
    }
    return list;
  }

  private static read(key: string): QuickCardBinding | null {
    const raw = AppSettingsStore.getString(key, '');
    if (raw.length === 0) {
      return null;
    }
    return QuickCardStore.parse(raw);
  }

  private static parse(json: string): QuickCardBinding | null {
    try {
      const parsed = JSON.parse(json) as QuickCardBinding;
      if (parsed.kind === undefined || parsed.kind === null || parsed.kind.length === 0) {
        // 早期保存的记录没有类型字段，都是快捷开关卡
        parsed.kind = CardKind.QUICK;
      }
      if (parsed.dids === undefined || parsed.dids === null) {
        // 早期保存的记录没有单独选过设备
        parsed.dids = [];
      }
      return parsed;
    } catch (err) {
    }
    return null;
  }
}
