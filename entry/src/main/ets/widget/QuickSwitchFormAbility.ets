/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * Copyright (C) 2026 miharmony 项目开发者
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import { Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { AppSettingsStore } from '../storage/AppSettingsStore';
import {
  CardKind,
  EnvironmentData,
  EnvironmentSensor,
  QuickCardBinding,
  QuickCardStore,
  cardFormByName,
  cardKindNeedsDevice
} from '../storage/QuickCardStore';
import { xiaomiDataService } from '../services/XiaomiDataService';
import { DeviceController } from '../controllers/DeviceController';
import { DevicePropertyParam, DevicePropertyResult } from '../controllers/DeviceTransport';
import { XiaomiAuthError } from '../models/XiaomiErrors';
import { celsiusToFahrenheit, isCelsiusUnit } from '../utils/TemperatureDisplay';
import { Logger } from '../utils/Logger';

/** 卡片页面里显示的状态；卡片服务把这些值作为字符串传给卡片 */
const STATE_LOADING: string = 'loading';
const STATE_READY: string = 'ready';
const STATE_ON: string = 'on';
const STATE_OFF: string = 'off';
const STATE_OFFLINE: string = 'offline';
const STATE_UNBOUND: string = 'unbound';
const STATE_LOGGED_OUT: string = 'loggedOut';
const STATE_ERROR: string = 'error';
const STATE_EMPTY: string = 'empty';

/**
 * 应用读到设备状态或环境数据之后，这段时间内的数据视为当前数据：卡片服务直接使用，不再联网。
 * 应用每次读完一轮数据都会重新发布；超过这段时间的数据可能是应用之前读到的，仍需联网核对。
 */
const FRESH_DATA_MS: number = 60 * 1000;
/** 活跃窗口内两次刷新的间隔（分钟）。5 分钟是系统允许的最短时间 */
const FAST_REFRESH_MINUTES: number = 5;
/**
 * 点按卡片、添加卡片或应用刚退到后台之后，卡片保持快速刷新的时长。
 *
 * 系统只允许第三方应用定时刷新卡片：常规是每 30 分钟一次。在用户刚操作过之后的这段时间里，
 * 卡片服务每次刷新时会向系统申请 5 分钟后的下一次刷新。
 */
const ACTIVE_WINDOW_MS: number = 30 * 60 * 1000;
/**
 * 每张卡片每天最多申请多少次快速刷新。
 *
 * 系统规定每张卡片每天最多定时刷新 50 次，每 30 分钟一次的常规刷新也计入其中。
 * 这里只占用一部分，其余留给常规刷新；达到上限后这张卡片回到每 30 分钟刷新一次，到第二天重新计算。
 */
const FAST_REFRESH_DAILY_BUDGET: number = 24;
/** 切换开关后回读设备状态的时间点：先立即读，读到的不是目标状态时隔一会儿再读 */
const CONFIRM_DELAYS_MS: number[] = [0, 700, 1500];

/** 多设备卡片里一台设备的状态，以及它在卡片上需要显示的信息 */
class CardDeviceState {
  binding: QuickCardBinding = new QuickCardBinding();
  /** 设备是否开启 */
  on: boolean = false;
  /** 没有读到设备的开关状态（通常是设备离线） */
  offline: boolean = false;
}

/**
 * 桌面卡片的卡片服务，负责应用提供的全部卡片。
 *
 * 负责四件事：
 *   1. 新卡片添加时，把应用里选好的设备绑定到这张卡片上；
 *   2. 读取设备的开关状态并刷新卡片；
 *   3. 收到卡片上的点按后切换设备的开关，再把结果刷回卡片；
 *   4. 在用户刚操作过之后的一段时间里，让卡片刷新得快一些。
 *
 * 刷新时优先使用应用发布的数据：应用在前台时读到的设备状态和环境数据会保存在设置存储里，
 * 读取时间还不久的直接使用，卡片服务不必再联网；其余情况才通过云端接口读取。
 *
 * 显示单台设备的卡片（快捷开关卡、设备开关卡）按各自绑定的设备刷新；
 * 显示多台设备的卡片（全部设备卡、设备网格卡）使用应用发布的常用设备清单。
 * 设备控制走和应用相同的云端接口，登录信息与应用共用，不需要再登录一次。
 */
export default class QuickSwitchFormAbility extends FormExtensionAbility {
  /** 最近一次刷新多设备卡片时，有多少台设备的状态是卡片服务联网读取的（其余来自应用发布的状态） */
  private lastCloudDevices: number = 0;

  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId = this.formIdOf(want);
    const formName = this.paramOfString(want, formInfo.FormParam.NAME_KEY);
    AppSettingsStore.init(this.context);
    const kind = cardFormByName(formName).kind;
    let binding: QuickCardBinding | null = null;
    if (cardKindNeedsDevice(kind)) {
      // 优先使用应用里刚选好的设备；没有的话沿用上一次选过的设备
      binding = QuickCardStore.takePending();
      if (binding === null) {
        binding = QuickCardStore.lastBinding();
      }
    }
    if (binding === null) {
      // 还没有设备：先记下这张卡片的类型，等用户在应用里选好设备后再绑定
      binding = new QuickCardBinding();
    }
    binding.kind = kind;
    QuickCardStore.bind(formId, binding);
    // 刚添加的卡片按「用户刚操作过」处理：先显示应用已发布的状态，随后进入快速刷新
    this.run(formId, true);
    return formBindingData.createFormBindingData(this.initialData(formId, kind, binding));
  }

  onUpdateForm(formId: string): void {
    this.run(formId, false);
  }

  onCastToNormalForm(formId: string): void {
    this.run(formId, false);
  }

  /**
   * 卡片被点按。
   *
   * message 是卡片传来的参数序列化后的字符串，cmd 取值：
   * toggle（切换一台设备，did 指定是哪一台；不带 did 时指这张卡片绑定的设备）、
   * toggleAll（切换全部设备）、refresh（重新读取）。
   */
  onFormEvent(formId: string, message: string): void {
    const params = this.parseMessage(message);
    const cmd: string = params['cmd'];
    if (cmd === 'toggleAll') {
      this.toggleAll(formId);
    } else if (cmd === 'toggle') {
      this.toggle(formId, params['did']);
    } else if (cmd === 'refresh') {
      this.run(formId, true);
    }
  }

  onRemoveForm(formId: string): void {
    AppSettingsStore.init(this.context);
    QuickCardStore.unbind(formId);
    QuickCardStore.clearFastRefresh(formId);
  }

  /** 从系统传入的参数里取出卡片编号 */
  private formIdOf(want: Want): string {
    return this.paramOfString(want, formInfo.FormParam.IDENTITY_KEY);
  }

  private paramOfString(want: Want, key: string): string {
    const params = want.parameters;
    if (params === undefined || params === null) {
      return '';
    }
    const value = params[key];
    return value === undefined || value === null ? '' : String(value);
  }

  /** 重新读取设置文件后再初始化，保证能看到应用里刚写入的设备选择 */
  private async prepare(): Promise<void> {
    await AppSettingsStore.reloadFromDisk(this.context);
    AppSettingsStore.init(this.context);
  }

  // ==================== 刷新 ====================

  /**
   * 刷新一张卡片，这是系统通知刷新、点按卡片和添加卡片时统一的入口。
   *
   * @param active 用户刚在这张卡片上操作过（点按、刚添加）。这时会延长「快速刷新」的活跃窗口
   */
  private async run(formId: string, active: boolean): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    await this.prepare();
    let next = 'off';
    if (active) {
      next = await this.activate(formId);
    } else {
      next = await this.scheduleFastRefresh(formId);
    }
    // 先申请下一次刷新、再刷新卡片：刷新要联网，可能耗时较长，放在后面可能来不及申请
    let source = 'error';
    try {
      source = await this.refresh(formId);
    } catch (err) {
      Logger.warn('card refresh failed, %{public}s', err instanceof Error ? err.message : String(err));
    }
    Logger.info(`card ${this.cardLabel(formId)} refreshed: data=${source}, next=${next}`);
  }

  /**
   * 用户刚在这张卡片上操作过：延长「快速刷新」的活跃窗口，并申请窗口内的下一次刷新。
   * 要在重新读取设置文件之后调用。返回值说明下一次刷新的安排，见 scheduleFastRefresh。
   */
  private async activate(formId: string): Promise<string> {
    QuickCardStore.extendActiveWindow(ACTIVE_WINDOW_MS);
    const next = await this.scheduleFastRefresh(formId);
    Logger.info(`card ${this.cardLabel(formId)} touched: next=${next}`);
    return next;
  }

  /**
   * 活跃窗口内，向系统申请一次 5 分钟后的刷新；窗口之外不做任何安排。
   *
   * 系统限制每张卡片每天的定时刷新次数，所以每张卡片每天只申请有限次，用完后回到常规的 30 分钟一次。
   * 系统拒绝申请时（通常是当天的次数已经用完），这张卡片当天不再申请。
   *
   * @return fast（已申请 5 分钟后的刷新）、off（不在活跃窗口内）、quota（今天的申请次数已用完）、
   *         rejected（系统拒绝了申请）
   */
  private async scheduleFastRefresh(formId: string): Promise<string> {
    if (!QuickCardStore.isActive()) {
      return 'off';
    }
    if (!QuickCardStore.takeFastRefresh(formId, FAST_REFRESH_DAILY_BUDGET)) {
      return 'quota';
    }
    try {
      await formProvider.setFormNextRefreshTime(formId, FAST_REFRESH_MINUTES);
      return 'fast';
    } catch (err) {
      QuickCardStore.blockFastRefresh(formId);
      Logger.warn('card fast refresh rejected, %{public}s', err instanceof Error ? err.message : String(err));
      return 'rejected';
    }
  }

  /** 日志里用的卡片简称：卡片类型加卡片编号的末四位 */
  private cardLabel(formId: string): string {
    const binding = QuickCardStore.bindingFor(formId);
    return `${binding === null ? '?' : binding.kind}#${formId.slice(-4)}`;
  }

  /**
   * 按卡片的类型刷新（调用前已经重新读取过设置文件）。
   *
   * @return 数据的来源：app（应用发布的状态）、cloud（云端接口）、sensors（卡片服务自己读的传感器）、
   *         cached（应用之前发布的数据）、unbound、empty、loggedOut、error
   */
  private async refresh(formId: string): Promise<string> {
    if (formId.length === 0) {
      return 'none';
    }
    let binding = QuickCardStore.bindingFor(formId);
    if (binding === null) {
      binding = new QuickCardBinding();
      QuickCardStore.bind(formId, binding);
    }
    if (cardKindNeedsDevice(binding.kind)) {
      return await this.refreshDeviceCard(formId, binding);
    }
    if (binding.kind === CardKind.ENV) {
      return await this.refreshEnvCard(formId);
    }
    return await this.refreshGroupCard(formId, binding);
  }

  /** 显示单台设备的卡片：读取这台设备的开关状态并刷新卡片 */
  private async refreshDeviceCard(formId: string, binding: QuickCardBinding): Promise<string> {
    // 这张卡片还没有绑定设备时（添加卡片前没有在应用里选设备），尝试用应用里刚选好的设备绑定上
    let current = binding;
    if (current.did.length === 0) {
      const pending = QuickCardStore.takePending();
      if (pending !== null) {
        pending.kind = current.kind;
        QuickCardStore.bind(formId, pending);
        current = pending;
      }
    }
    if (current.did.length === 0) {
      await this.pushDeviceCard(formId, current, STATE_UNBOUND);
      return 'unbound';
    }
    // 应用不久前读到过这台设备的状态：直接使用，不再联网
    const published = QuickCardStore.freshState(current.did, FRESH_DATA_MS);
    if (published !== null) {
      await this.pushDeviceCard(formId, current, published ? STATE_ON : STATE_OFF);
      return 'app';
    }
    try {
      const controller = await this.controller();
      const on = await this.readSwitch(controller, current);
      if (on === null) {
        await this.pushDeviceCard(formId, current, STATE_OFFLINE);
      } else {
        await this.pushDeviceCard(formId, current, on ? STATE_ON : STATE_OFF);
      }
      return 'cloud';
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      Logger.warn('card refresh failed, %{public}s', message);
      const loggedOut = err instanceof XiaomiAuthError;
      await this.pushDeviceCard(formId, current, loggedOut ? STATE_LOGGED_OUT : STATE_ERROR);
      return loggedOut ? 'loggedOut' : 'error';
    }
  }

  /** 显示多台设备的卡片：读取常用设备清单里每一台设备的开关状态并刷新卡片 */
  private async refreshGroupCard(formId: string, binding: QuickCardBinding): Promise<string> {
    try {
      const devices = this.groupDevicesFor(binding);
      if (devices.length === 0) {
        // 这张卡片单独选过设备、但选中的设备现在都不在常用设备清单里时，提示重新选择
        const empty = binding.dids.length > 0 ? STATE_UNBOUND : STATE_EMPTY;
        await this.pushGroupCard(formId, binding.kind, [], empty, 0);
        return 'empty';
      }
      const states = await this.readGroupForRefresh(devices);
      await this.pushGroupCard(formId, binding.kind, states, STATE_READY, states.length);
      // lastCloudDevices 是 readGroupForRefresh 刚刚联网读取的设备数
      return this.lastCloudDevices === 0 ? 'app' : `app+cloud${this.lastCloudDevices}`;
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      Logger.warn('card refresh failed, %{public}s', message);
      const loggedOut = err instanceof XiaomiAuthError;
      await this.pushGroupCard(formId, binding.kind, [], loggedOut ? STATE_LOGGED_OUT : STATE_ERROR, 0);
      return loggedOut ? 'loggedOut' : 'error';
    }
  }

  /**
   * 环境卡：把应用发布的环境数据整理成卡片内容。
   *
   * 应用刚读到的数据直接使用。应用的数据已经有一阵子没更新时（通常是应用不在前台），
   * 卡片服务按应用发布的传感器清单自己读取一次，卡片上的数据和「多久前更新」都会跟着刷新；
   * 传感器暂时读不到时，继续显示上一次的数据。
   */
  private async refreshEnvCard(formId: string): Promise<string> {
    let env = QuickCardStore.environment();
    if (env !== null && Date.now() - env.updatedAt <= FRESH_DATA_MS) {
      await this.push(formId, this.envCardData(formId, env, false));
      return 'app';
    }
    try {
      await xiaomiDataService.ensureReady();
    } catch (err) {
      // 未登录：卡片提示先登录
      await this.push(formId, this.envCardData(formId, null, true));
      return 'loggedOut';
    }
    const sensors = QuickCardStore.environmentSensors();
    if (sensors.length > 0) {
      try {
        const read = await this.readEnvironment(sensors, env);
        if (read !== null) {
          env = read;
          // 读传感器花了一些时间，写入之前重新读取设置文件，避免覆盖应用在这期间写入的数据
          await this.prepare();
          QuickCardStore.setEnvironment(read);
          await this.push(formId, this.envCardData(formId, env, false));
          return 'sensors';
        }
      } catch (err) {
        Logger.warn('card environment refresh failed, %{public}s', err instanceof Error ? err.message : String(err));
      }
    }
    await this.push(formId, this.envCardData(formId, env, false));
    return env === null ? 'empty' : 'cached';
  }

  // ==================== 点按 ====================

  /** 切换一台设备的开关，再把切换后的状态刷回卡片 */
  private async toggle(formId: string, did: string): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    await this.prepare();
    await this.activate(formId);
    const binding = QuickCardStore.bindingFor(formId);
    if (binding === null) {
      return;
    }
    if (cardKindNeedsDevice(binding.kind)) {
      await this.toggleDeviceCard(formId, binding);
      return;
    }
    // 多设备卡片：切换点按的那一台；没有带设备编号时不做任何操作
    const devices = this.groupDevicesFor(binding);
    let target: QuickCardBinding | null = null;
    for (let i = 0; i < devices.length; i++) {
      if (devices[i].did === did) {
        target = devices[i];
      }
    }
    if (target === null) {
      return;
    }
    try {
      const controller = await this.controller();
      // 切换之前这台设备的状态从云端读取，不使用应用发布的状态：应用上次读到的可能已经过时
      const on = await this.readSwitch(controller, target);
      if (on !== null) {
        await controller.setProperty(target.did, target.siid, target.piid, !on);
      }
      const states = await this.readGroupForRefresh(devices);
      // 刚切换的那一台以切换之后回读的结果为准，不采用应用之前发布的状态
      if (on !== null) {
        const confirmed = await this.readSwitchAfterSet(controller, target, !on);
        for (let i = 0; i < states.length; i++) {
          if (states[i].binding.did === target.did) {
            states[i].on = confirmed === true;
            states[i].offline = confirmed === null;
          }
        }
      }
      await this.pushGroupCard(formId, binding.kind, states, STATE_READY, states.length);
      Logger.info(`card ${this.cardLabel(formId)} switch one device: ${on === null ? 'offline' : 'done'}`);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      Logger.warn('card toggle failed, %{public}s', message);
      await this.refreshGroupCard(formId, binding);
    }
  }

  private async toggleDeviceCard(formId: string, binding: QuickCardBinding): Promise<void> {
    if (binding.did.length === 0) {
      await this.pushDeviceCard(formId, binding, STATE_UNBOUND);
      return;
    }
    try {
      const controller = await this.controller();
      const before = await this.readSwitch(controller, binding);
      if (before === null) {
        await this.pushDeviceCard(formId, binding, STATE_OFFLINE);
        return;
      }
      await controller.setProperty(binding.did, binding.siid, binding.piid, !before);
      const after = await this.readSwitchAfterSet(controller, binding, !before);
      await this.pushDeviceCard(formId, binding, after === null ? STATE_OFFLINE : (after ? STATE_ON : STATE_OFF));
      Logger.info(`card ${this.cardLabel(formId)} switch: ${after === null ? 'offline' : (after ? 'on' : 'off')}`);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      Logger.warn('card toggle failed, %{public}s', message);
      await this.pushDeviceCard(formId, binding, err instanceof XiaomiAuthError ? STATE_LOGGED_OUT : STATE_ERROR);
    }
  }

  /** 全部开关：只要不是全部开启，点一下就全部开启；已经全部开启时，点一下全部关闭 */
  private async toggleAll(formId: string): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    await this.prepare();
    await this.activate(formId);
    const binding = QuickCardStore.bindingFor(formId);
    if (binding === null || cardKindNeedsDevice(binding.kind)) {
      return;
    }
    try {
      const devices = this.groupDevicesFor(binding);
      if (devices.length === 0) {
        await this.pushGroupCard(formId, binding.kind, [], STATE_EMPTY, 0);
        return;
      }
      const controller = await this.controller();
      const states = await this.readGroup(controller, devices);
      let allOn = true;
      for (let i = 0; i < states.length; i++) {
        if (states[i].offline || !states[i].on) {
          allOn = false;
        }
      }
      const target = !allOn;
      for (let i = 0; i < devices.length; i++) {
        if (states[i].offline) {
          continue;
        }
        if (states[i].on !== target) {
          try {
            await controller.setProperty(devices[i].did, devices[i].siid, devices[i].piid, target);
          } catch (err) {
            Logger.warn('card toggle all failed for %{public}s, %{public}s', devices[i].did,
              err instanceof Error ? err.message : String(err));
          }
        }
      }
      // 切换之后从云端重新读取全部设备，不使用应用发布的状态
      const after = await this.readGroup(controller, devices);
      await this.pushGroupCard(formId, binding.kind, after, STATE_READY, after.length);
      Logger.info(`card ${this.cardLabel(formId)} switch all: ${target ? 'on' : 'off'}`);
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      Logger.warn('card toggle all failed, %{public}s', message);
      await this.refreshGroupCard(formId, binding);
    }
  }

  // ==================== 设备状态读取 ====================

  /** 取得走云端通道的设备控制器；未登录时这里会抛出鉴权错误 */
  private async controller(): Promise<DeviceController> {
    await xiaomiDataService.ensureReady();
    return xiaomiDataService.getDeviceController();
  }

  /**
   * 读取电源属性。返回 true / false 表示开 / 关；
   * 返回 null 表示没有读到值（通常是设备离线）。
   */
  private async readSwitch(controller: DeviceController, binding: QuickCardBinding): Promise<boolean | null> {
    const params: DevicePropertyParam[] = [{
      did: binding.did,
      siid: binding.siid,
      piid: binding.piid
    }];
    const results: DevicePropertyResult[] = await controller.getProperties(binding.did, params);
    if (results.length === 0 || results[0].value === undefined || results[0].value === null) {
      return null;
    }
    return this.isTrue(results[0].value);
  }

  /** 一次性读取一组设备的电源属性 */
  private async readGroup(controller: DeviceController, devices: QuickCardBinding[]): Promise<CardDeviceState[]> {
    const params: DevicePropertyParam[] = [];
    for (let i = 0; i < devices.length; i++) {
      const param: DevicePropertyParam = {
        did: devices[i].did,
        siid: devices[i].siid,
        piid: devices[i].piid
      };
      params.push(param);
    }
    const results: DevicePropertyResult[] = await controller.getProperties(devices[0].did, params);
    const states: CardDeviceState[] = [];
    for (let i = 0; i < devices.length; i++) {
      const state = new CardDeviceState();
      state.binding = devices[i];
      let value: Object | undefined = undefined;
      // 按设备编号、服务编号、属性编号三项匹配，不依赖返回顺序
      for (let j = 0; j < results.length; j++) {
        if (results[j].did === devices[i].did && results[j].siid === devices[i].siid &&
          results[j].piid === devices[i].piid) {
          value = results[j].value;
        }
      }
      if (value === undefined || value === null) {
        state.offline = true;
      } else {
        state.on = this.isTrue(value);
      }
      states.push(state);
    }
    return states;
  }

  private isTrue(value: Object): boolean {
    return value === true || value === 1 || value === 'true' || value === '1';
  }

  /**
   * 一张多设备卡片显示的设备。
   *
   * 卡片单独选过设备时，按选定的顺序返回常用设备清单里对应的设备（清单里已经没有的设备会被略过）；
   * 没有单独选过时，返回应用发布的整份常用设备清单，由卡片页面决定显示前几台。
   */
  private groupDevicesFor(binding: QuickCardBinding): QuickCardBinding[] {
    const published = QuickCardStore.groupDevices();
    if (binding.dids.length === 0) {
      return published;
    }
    const list: QuickCardBinding[] = [];
    for (let i = 0; i < binding.dids.length; i++) {
      for (let j = 0; j < published.length; j++) {
        if (published[j].did === binding.dids[i]) {
          list.push(published[j]);
        }
      }
    }
    return list;
  }

  /**
   * 刷新多设备卡片时读取一组设备的开关状态。
   *
   * 应用不久前读到过状态的设备直接使用；其余设备（离线的、应用没有读到的）才联网读取。
   * 全部设备都发布过时不产生网络请求。
   */
  private async readGroupForRefresh(devices: QuickCardBinding[]): Promise<CardDeviceState[]> {
    const states: CardDeviceState[] = [];
    const missing: QuickCardBinding[] = [];
    const missingIndexes: number[] = [];
    for (let i = 0; i < devices.length; i++) {
      const state = new CardDeviceState();
      state.binding = devices[i];
      const published = QuickCardStore.freshState(devices[i].did, FRESH_DATA_MS);
      if (published === null) {
        missing.push(devices[i]);
        missingIndexes.push(i);
      } else {
        state.on = published;
      }
      states.push(state);
    }
    if (missing.length > 0) {
      const controller = await this.controller();
      const read = await this.readGroup(controller, missing);
      for (let j = 0; j < read.length; j++) {
        states[missingIndexes[j]] = read[j];
      }
    }
    this.lastCloudDevices = missing.length;
    return states;
  }

  /**
   * 切换开关之后回读设备的开关状态。
   *
   * 有的设备在收到切换指令后的一小段时间里仍然报告原来的状态，立即回读会把卡片刷回切换前的样子。
   * 所以读到目标状态就停止；读不到时隔一会儿再读，几次之后以最后一次读到的为准。
   * 每次回读都因为网络原因失败时，按目标状态显示（切换指令已经发出）。
   */
  private async readSwitchAfterSet(controller: DeviceController, binding: QuickCardBinding,
    target: boolean): Promise<boolean | null> {
    let value: boolean | null = null;
    let failed = 0;
    for (let i = 0; i < CONFIRM_DELAYS_MS.length; i++) {
      if (CONFIRM_DELAYS_MS[i] > 0) {
        await this.delay(CONFIRM_DELAYS_MS[i]);
      }
      try {
        value = await this.readSwitch(controller, binding);
      } catch (err) {
        failed++;
        continue;
      }
      if (value === target) {
        break;
      }
    }
    return failed === CONFIRM_DELAYS_MS.length ? target : value;
  }

  /** 等待一段时间 */
  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, ms);
    });
  }

  /**
   * 读取传感器，算出温度、湿度、PM2.5 的平均值，口径与应用「信息」页一致：
   * 每一项取所有读到数值的传感器的平均值，温度按应用设置的显示单位换算。
   * 一项数值都没有读到时返回 null。
   *
   * @param published 应用上一次发布的环境数据，用来取温度的显示单位
   */
  private async readEnvironment(sensors: EnvironmentSensor[],
    published: EnvironmentData | null): Promise<EnvironmentData | null> {
    const controller = await this.controller();
    const params: DevicePropertyParam[] = [];
    for (let i = 0; i < sensors.length; i++) {
      const param: DevicePropertyParam = {
        did: sensors[i].did,
        siid: sensors[i].siid,
        piid: sensors[i].piid
      };
      params.push(param);
    }
    const results = await controller.getProperties(sensors[0].did, params);
    const sums: Record<string, number> = {};
    const counts: Record<string, number> = {};
    let temperatureUnit: string = '';
    for (let i = 0; i < sensors.length; i++) {
      const sensor = sensors[i];
      let value: Object | undefined = undefined;
      // 按设备编号、服务编号、属性编号三项匹配，不依赖返回顺序
      for (let j = 0; j < results.length; j++) {
        if (results[j].did === sensor.did && results[j].siid === sensor.siid &&
          results[j].piid === sensor.piid) {
          value = results[j].value;
        }
      }
      const numeric = Number(value);
      if (value === undefined || value === null || Number.isNaN(numeric)) {
        continue;
      }
      const sum: number | undefined = sums[sensor.metric];
      const count: number | undefined = counts[sensor.metric];
      sums[sensor.metric] = (sum ?? 0) + numeric;
      counts[sensor.metric] = (count ?? 0) + 1;
      if (sensor.metric === 'temperature' && temperatureUnit.length === 0) {
        temperatureUnit = sensor.unit;
      }
    }
    const data = new EnvironmentData();
    const temperature = this.metricAverage(sums, counts, 'temperature');
    data.temperature = temperature === null ? null : this.displayTemperature(temperature, temperatureUnit, published);
    data.humidity = this.metricAverage(sums, counts, 'humidity');
    data.pm25 = this.metricAverage(sums, counts, 'pm25');
    data.temperatureUnit = published !== null && published.temperatureUnit === '°F' ? '°F' : '°C';
    if (data.temperature === null && data.humidity === null && data.pm25 === null) {
      return null;
    }
    data.updatedAt = Date.now();
    return data;
  }

  /** 某一项的平均值；没有传感器读到数值时返回 null */
  private metricAverage(sums: Record<string, number>, counts: Record<string, number>,
    metric: string): number | null {
    const count: number | undefined = counts[metric];
    const sum: number | undefined = sums[metric];
    if (count === undefined || count === 0) {
      return null;
    }
    return (sum ?? 0) / count;
  }

  /** 温度换算成应用设置的显示单位：传感器上报摄氏度、应用设置为华氏度时换算成华氏度 */
  private displayTemperature(value: number, unit: string, published: EnvironmentData | null): number {
    if (published === null || published.temperatureUnit !== '°F') {
      return value;
    }
    return isCelsiusUnit(unit) ? celsiusToFahrenheit(value) : value;
  }

  // ==================== 卡片数据 ====================

  /**
   * 环境卡的数据。
   *
   * @param env        应用发布的环境数据；应用还没有发布过时为 null
   * @param loggedOut  是否因为未登录而读不到数据
   */
  private envCardData(formId: string, env: EnvironmentData | null, loggedOut: boolean): Record<string, string> {
    const data: Record<string, string> = {};
    data['formId'] = formId;
    if (env === null) {
      data['state'] = loggedOut ? STATE_LOGGED_OUT : STATE_EMPTY;
      return data;
    }
    const temperature: number | null = env.temperature ?? null;
    const humidity: number | null = env.humidity ?? null;
    const pm25: number | null = env.pm25 ?? null;
    if (temperature === null && humidity === null && pm25 === null) {
      data['state'] = STATE_EMPTY;
      return data;
    }
    data['state'] = STATE_READY;
    data['temperature'] = temperature === null ? '--' : temperature.toFixed(1);
    data['temperatureUnit'] = env.temperatureUnit.length > 0 ? env.temperatureUnit : '°C';
    data['humidity'] = humidity === null ? '--' : String(Math.round(humidity));
    data['airText'] = pm25 === null ? '--' : this.airText(pm25);
    data['airLevel'] = pm25 === null ? 'none' : this.airLevel(pm25);
    data['updatedText'] = this.updatedText(env.updatedAt);
    return data;
  }

  /** 空气质量按 PM2.5 分三档：优、良、差 */
  private airText(pm25: number): string {
    if (pm25 <= 35) {
      return '优';
    }
    return pm25 <= 75 ? '良' : '差';
  }

  private airLevel(pm25: number): string {
    if (pm25 <= 35) {
      return 'good';
    }
    return pm25 <= 75 ? 'fair' : 'poor';
  }

  /** 数据的采集时间换算成「刚刚更新」「N 分钟前」「N 小时前」 */
  private updatedText(updatedAt: number): string {
    const minutes = Math.floor((Date.now() - updatedAt) / 60000);
    if (minutes < 1) {
      return '刚刚更新';
    }
    if (minutes < 60) {
      return `${minutes} 分钟前`;
    }
    return `${Math.floor(minutes / 60)} 小时前`;
  }

  /** 卡片刚添加、还没有读到任何状态时显示的内容 */
  private initialData(formId: string, kind: string, binding: QuickCardBinding): Record<string, string> {
    if (cardKindNeedsDevice(kind)) {
      return this.deviceCardData(formId, binding, STATE_LOADING);
    }
    if (kind === CardKind.ENV) {
      const data: Record<string, string> = {};
      data['formId'] = formId;
      data['state'] = STATE_LOADING;
      return data;
    }
    return this.groupCardData(formId, kind, [], STATE_LOADING, 0);
  }

  /**
   * 显示单台设备的卡片的数据。
   *
   * 卡片页面拿到的数据都会被转成字符串，所以这里的值全部用字符串表示。
   */
  private deviceCardData(formId: string, binding: QuickCardBinding, state: string): Record<string, string> {
    const data: Record<string, string> = {};
    // 卡片把自己的编号带着：点按未绑定设备的卡片时，应用据此知道该把选中的设备绑定到哪张卡片
    data['formId'] = formId;
    // 设备编号：点按卡片上开关以外的区域时，应用据此直接打开这台设备的详情页
    data['deviceId'] = binding.did;
    data['deviceName'] = binding.did.length === 0 ? '选择设备' : binding.name;
    data['icon'] = binding.did.length === 0 ? 'generic' : binding.icon;
    data['tone'] = binding.did.length === 0 ? 'neutral' : binding.tone;
    data['state'] = state;
    data['isOn'] = state === STATE_ON ? 'true' : 'false';
    data['statusText'] = this.statusText(state);
    return data;
  }

  private statusText(state: string): string {
    if (state === STATE_ON) {
      return '已开启';
    }
    if (state === STATE_OFF) {
      return '已关闭';
    }
    if (state === STATE_OFFLINE) {
      return '设备离线，点此查看';
    }
    if (state === STATE_UNBOUND) {
      return '点此选择要控制的设备';
    }
    if (state === STATE_LOGGED_OUT) {
      return '点此登录后使用';
    }
    if (state === STATE_ERROR) {
      return '操作失败，点此重试';
    }
    return '正在读取…';
  }

  /**
   * 显示多台设备的卡片的数据。
   *
   * devices 是一个 JSON 字符串，卡片页面自己解析；每一项包含设备编号、名称、图标、色调和开关状态。
   *
   * @param state   卡片状态
   * @param total   常用设备清单里的设备总数
   */
  private groupCardData(formId: string, kind: string, states: CardDeviceState[], state: string,
    total: number): Record<string, string> {
    // 全部设备卡显示 4 台；设备网格卡有 12 个位置，其中最后一个留给「更多」
    const limit = kind === CardKind.GRID ? 11 : 4;
    const data: Record<string, string> = {};
    const items: string[] = [];
    let onCount = 0;
    let offlineCount = 0;
    for (let i = 0; i < states.length; i++) {
      if (states[i].offline) {
        offlineCount++;
      } else if (states[i].on) {
        onCount++;
      }
      if (i < limit) {
        items.push(this.groupItemJson(states[i]));
      }
    }
    let master = 'off';
    if (onCount > 0 && onCount + offlineCount === states.length) {
      master = 'on';
    } else if (onCount > 0) {
      master = 'partial';
    }
    data['formId'] = formId;
    data['state'] = state;
    data['devices'] = `[${items.join(',')}]`;
    data['onCount'] = String(onCount);
    data['deviceCount'] = String(total);
    data['masterState'] = master;
    data['more'] = total > limit ? 'true' : 'false';
    data['statusText'] = this.groupStatusText(state, onCount, total);
    return data;
  }

  /** 多设备卡片里一台设备的数据，序列化成 JSON 字符串 */
  private groupItemJson(state: CardDeviceState): string {
    const item: Record<string, Object> = {};
    item['did'] = state.binding.did;
    item['name'] = state.binding.name;
    item['icon'] = state.binding.icon;
    item['tone'] = state.binding.tone;
    // 开启与离线必须是真正的布尔值：卡片页面按布尔值判断。
    // 写成字符串时，'false' 也会被当成「是」，页面会把每台设备都看作离线，点按不再切换开关。
    item['on'] = state.on;
    item['offline'] = state.offline;
    return JSON.stringify(item);
  }

  private groupStatusText(state: string, onCount: number, total: number): string {
    if (state === STATE_EMPTY) {
      return '还没有可以开关的设备';
    }
    if (state === STATE_UNBOUND) {
      return '点此选择要显示的设备';
    }
    if (state === STATE_LOGGED_OUT) {
      return '点此登录后使用';
    }
    if (state === STATE_ERROR) {
      return '读取失败，点此重试';
    }
    if (state === STATE_LOADING) {
      return '正在读取…';
    }
    return `${onCount} 台开启 / 共 ${total} 台`;
  }

  private async pushDeviceCard(formId: string, binding: QuickCardBinding, state: string): Promise<void> {
    await this.push(formId, this.deviceCardData(formId, binding, state));
  }

  private async pushGroupCard(formId: string, kind: string, states: CardDeviceState[], state: string,
    total: number): Promise<void> {
    await this.push(formId, this.groupCardData(formId, kind, states, state, total));
  }

  private async push(formId: string, data: Record<string, string>): Promise<void> {
    try {
      await formProvider.updateForm(formId, formBindingData.createFormBindingData(data));
    } catch (err) {
      // 卡片已被移除时更新会失败，属于正常情况
      Logger.warn('card update failed, %{public}s', err instanceof Error ? err.message : String(err));
    }
  }

  /** 解析卡片传来的参数；无法按 JSON 解析时按空参数处理 */
  private parseMessage(message: string): Record<string, string> {
    const params: Record<string, string> = {};
    if (message === undefined || message === null || message.length === 0) {
      return params;
    }
    try {
      const parsed = JSON.parse(message) as Record<string, Object>;
      if (parsed instanceof Object && !(parsed instanceof Array)) {
        const cmd = parsed['cmd'];
        if (cmd !== undefined && cmd !== null) {
          params['cmd'] = String(cmd);
        }
        const did = parsed['did'];
        if (did !== undefined && did !== null) {
          params['did'] = String(did);
        }
        return params;
      }
    } catch (err) {
    }
    // 兼容不是 JSON 的情况：按关键字判断
    if (message.indexOf('toggleAll') >= 0) {
      params['cmd'] = 'toggleAll';
    } else if (message.indexOf('toggle') >= 0) {
      params['cmd'] = 'toggle';
    } else if (message.indexOf('refresh') >= 0) {
      params['cmd'] = 'refresh';
    }
    return params;
  }
}
