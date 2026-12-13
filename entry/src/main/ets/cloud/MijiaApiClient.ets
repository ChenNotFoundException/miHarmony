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

import {
  asNumber,
  asString
} from '../models/XiaomiAuthInfo';
import { XiaomiAuthError, XiaomiCloudError, XiaomiErrorCode } from '../models/XiaomiErrors';
import {
  parseXiaomiDevice,
  parseXiaomiHome,
  parseXiaomiScene,
  XiaomiDevice,
  XiaomiHome,
  XiaomiScene
} from '../models/XiaomiHomeModels';
import {
  XiaomiHttpClient,
  XiaomiHttpResponse
} from '../network/XiaomiHttpClient';
import {
  decryptMijiaRc4,
  genMijiaNonce,
  generateMijiaEncParams,
  getSignedMijiaNonce,
  mijiaParamsToForm
} from '../utils/MijiaCrypto';
import { util } from '@kit.ArkTS';
import { calcGroupId } from '../utils/CryptoUtils';
import { Logger } from '../utils/Logger';

export interface MijiaAuthData {
  userId: string;
  cUserId: string;
  passToken: string;
  ssecurity: string;
  serviceToken: string;
  deviceId: string;
  passO: string;
  userAgent: string;
  locale: string;
}

export class MijiaApiClient {
  private readonly baseUrl: string = 'https://api.mijia.tech/app';
  private auth: MijiaAuthData;

  constructor(auth: MijiaAuthData) {
    this.auth = auth;
  }

  updateAuth(auth: MijiaAuthData): void {
    this.auth = auth;
  }

  async request(uri: string, data: Object): Promise<Record<string, Object>> {
    const nonce = genMijiaNonce();
    const signedNonce = getSignedMijiaNonce(this.auth.ssecurity, nonce);
    const params = generateMijiaEncParams(
      uri,
      'POST',
      signedNonce,
      nonce,
      [{ key: 'data', value: JSON.stringify(data) }],
      this.auth.ssecurity
    );
    const form = mijiaParamsToForm(params);
    const response = await XiaomiHttpClient.postForm(`${this.baseUrl}${uri}`, form, {
      headers: this.requestHeaders()
    });
    if (response.status === 401) {
      throw new XiaomiAuthError(
        XiaomiErrorCode.AUTH_TOKEN_EXPIRED,
        '登录状态已失效，请重新扫码登录',
        401
      );
    }
    return this.parseResponse(response, this.auth.ssecurity, nonce) as Record<string, Object>;
  }

  async requestResult(uri: string, data: Object): Promise<Object> {
    const nonce = genMijiaNonce();
    const signedNonce = getSignedMijiaNonce(this.auth.ssecurity, nonce);
    const params = generateMijiaEncParams(
      uri,
      'POST',
      signedNonce,
      nonce,
      [{ key: 'data', value: JSON.stringify(data) }],
      this.auth.ssecurity
    );
    const response = await XiaomiHttpClient.postForm(`${this.baseUrl}${uri}`, mijiaParamsToForm(params), {
      headers: this.requestHeaders()
    });
    if (response.status === 401) {
      throw new XiaomiAuthError(
        XiaomiErrorCode.AUTH_TOKEN_EXPIRED,
        '登录状态已失效，请重新扫码登录',
        401
      );
    }
    return this.parseResponse(response, this.auth.ssecurity, nonce);
  }

  async getStatistics(
    did: string,
    key: string,
    dataType: string,
    limit: number,
    timeStart: number,
    timeEnd: number
  ): Promise<Object[]> {
    const data: MijiaStatisticsRequest = {
      did: did,
      key: key,
      data_type: dataType,
      limit: limit,
      time_start: timeStart,
      time_end: timeEnd
    };
    const result = await this.requestResult('/v2/user/statistics', data);
    if (result instanceof Array) {
      return result as Object[];
    }
    return [];
  }

  async getHomes(): Promise<XiaomiHome[]> {
    const data: MijiaHomeListRequest = {
      fg: true,
      fetch_share: true,
      fetch_share_dev: true,
      fetch_cariot: true,
      limit: 300,
      app_ver: 7,
      plat_form: 0
    };
    const result = await this.request('/v2/homeroom/gethome_merged', data);
    const resultKeys = Object.keys(result);
    const homelistRaw = result['homelist'];
    Logger.info('gethome_merged keys=%{public}s homelist=%{public}s share=%{public}s share2=%{public}s',
      resultKeys.join(','),
      homelistRaw instanceof Array ? `${homelistRaw.length}` : 'n/a',
      result['share_home_list'] instanceof Array ? `${(result['share_home_list'] as Object[]).length}` : 'n/a',
      result['share_homelist'] instanceof Array ? `${(result['share_homelist'] as Object[]).length}` : 'n/a');
    const homes: XiaomiHome[] = [];
    const seenHomeIds: string[] = [];
    const appendHomeList = (value: Object | undefined, source: string): void => {
      if (!(value instanceof Array)) {
        return;
      }
      for (let i = 0; i < value.length; i++) {
        const raw = value[i] as Record<string, Object>;
        const homeId = asString(raw['id']);
        if (homeId.length === 0 || seenHomeIds.indexOf(homeId) >= 0) {
          continue;
        }
        seenHomeIds.push(homeId);
        const uid = asString(raw['uid']);
        homes.push(parseXiaomiHome(raw, source, calcGroupId(uid, homeId)));
      }
    };
    appendHomeList(result['homelist'], 'homelist');
    appendHomeList(result['share_home_list'], 'share_home_list');
    appendHomeList(result['share_homelist'], 'share_homelist');
    return homes;
  }

  async getDevices(homeIds?: string[]): Promise<Record<string, XiaomiDevice>> {
    const allHomes = await this.getHomes();
    const homes: XiaomiHome[] = [];
    for (let i = 0; i < allHomes.length; i++) {
      if (homeIds === undefined || homeIds.indexOf(allHomes[i].homeId) >= 0) {
        homes.push(allHomes[i]);
      }
    }
    const result: Record<string, XiaomiDevice> = {};
    for (let i = 0; i < homes.length; i++) {
      const home = homes[i];
      const homeIdValue = home.homeId;
      const ownerId = home.uid;
      const devices = await this.getHomeDevices(homeIdValue, ownerId);
      for (let j = 0; j < devices.length; j++) {
        const device = devices[j];
        device.homeId = homeIdValue;
        device.homeName = home.name;
        result[device.did] = device;
      }
    }
    return result;
  }

  async getHomeDevices(homeId: string, ownerId: string): Promise<XiaomiDevice[]> {
    const devices: XiaomiDevice[] = [];
    let startDid = '';
    let previousStartDid = '';
    let hasMore = true;
    while (hasMore) {
      const data: MijiaHomeDeviceRequest = {
        home_owner: Number(ownerId),
        home_id: Number(homeId),
        limit: 200,
        start_did: startDid,
        get_split_device: true,
        support_smart_home: true,
        get_cariot_device: true,
        get_third_device: true
      };
      const result = await this.request('/home/home_device_list', data);
      const deviceInfo = result['device_info'];
      if (deviceInfo instanceof Array) {
        for (let i = 0; i < deviceInfo.length; i++) {
          const raw = deviceInfo[i] as Record<string, Object>;
          const normalized: Record<string, Object> = {};
          const keys = Object.keys(raw);
          for (let k = 0; k < keys.length; k++) {
            normalized[keys[k]] = raw[keys[k]];
          }
          normalized['spec_type'] = asString(raw['spec_type']);
          devices.push(parseXiaomiDevice(normalized));
        }
        previousStartDid = startDid;
        startDid = asString(result['max_did']);
        if (startDid.length > 0 && startDid === previousStartDid) {
          throw new XiaomiCloudError(`device pagination cursor did not advance for home ${homeId}`);
        }
        hasMore = result['has_more'] === true && startDid.length > 0;
      } else {
        hasMore = false;
      }
    }
    return devices;
  }

  async getProperties(params: Object[]): Promise<Object[]> {
    const data: MijiaPropertyGetRequest = {
      params: params,
      datasource: 1
    };
    const result = await this.requestResult('/miotspec/prop/get', data);
    if (result instanceof Array) {
      return result as Object[];
    }
    return [];
  }

  async setProperties(params: Object[]): Promise<Object[]> {
    const data: MijiaPropertySetRequest = {
      params: params
    };
    const result = await this.requestResult('/miotspec/prop/set', data);
    if (result instanceof Array) {
      return result as Object[];
    }
    return [];
  }

  async runAction(param: Object): Promise<Record<string, Object> | undefined> {
    const data: MijiaActionRequest = {
      params: param
    };
    const result = await this.requestResult('/miotspec/action', data);
    if (result === null || result === undefined) {
      return undefined;
    }
    return result as Record<string, Object>;
  }

  async checkNewMsg(beginAt: number = Math.floor(Date.now() / 1000) - 3600): Promise<Record<string, Object>> {
    const data: MijiaCheckNewMsgRequest = {
      begin_at: beginAt
    };
    return this.request('/v2/message/v2/check_new_msg', data);
  }

  /**
   * 已经验证可用的「接口地址 + 参数组合」的序号；-1 表示还没有找到。
   */
  private static messageListAttempt: number = -1;

  /**
   * 获取家庭消息列表（最近 7 天）。
   *
   * 这个接口没有公开资料。实测发现：原工程使用的地址 /v2/message/v2/list 对各种参数组合都返回
   * 「invalid param」，而地址 /v2/message/list 可以正常返回。这里把「地址 + 参数」的组合按顺序尝试，
   * 用第一个成功的组合读取消息，并记住它供之后使用；每次尝试的结果都记入日志。
   */
  async getMessageList(homeId: string, limit: number = 30): Promise<MijiaMessageItem[]> {
    const endAt = Math.floor(Date.now() / 1000);
    const beginAt = endAt - 7 * 24 * 3600;
    let uid = '';
    try {
      uid = await this.getHomeOwner(homeId);
    } catch (err) {
      uid = '';
    }
    const attempts = this.messageListAttempts(homeId, uid, beginAt, endAt, limit);
    const start = MijiaApiClient.messageListAttempt >= 0 ? MijiaApiClient.messageListAttempt : 0;
    let lastMessage = 'message list unavailable';
    let result: Record<string, Object> = {};
    let succeeded = false;
    for (let v = start; v < attempts.length; v++) {
      try {
        result = await this.request(attempts[v].path, attempts[v].params);
        MijiaApiClient.messageListAttempt = v;
        succeeded = true;
        break;
      } catch (err) {
        lastMessage = err instanceof Error ? err.message : String(err);
        Logger.warn('message list attempt %{public}d/%{public}d (%{public}s) failed: %{public}s', v + 1,
          attempts.length, attempts[v].path, lastMessage);
      }
    }
    if (!succeeded) {
      MijiaApiClient.messageListAttempt = -1;
      throw new XiaomiCloudError(lastMessage);
    }
    // 记录返回内容的结构（只记前 600 个字符），用于核对解析方式
    Logger.warn('message list result: %{public}s', JSON.stringify(result).slice(0, 600));
    return this.parseMessageList(result);
  }

  /**
   * 消息列表接口的「地址 + 参数」组合，按可能性从高到低排列。
   *
   * 实测 /v2/message/list 可以返回，所以排在最前；其余作为备选保留。
   */
  private messageListAttempts(homeId: string, uid: string, beginAt: number, endAt: number,
    limit: number): MessageAttempt[] {
    const variants = this.messageListVariants(homeId, uid, beginAt, endAt, limit);
    const list: MessageAttempt[] = [];
    for (let i = 0; i < variants.length; i++) {
      const attempt = new MessageAttempt();
      attempt.path = '/v2/message/list';
      attempt.params = variants[i];
      list.push(attempt);
    }
    for (let i = 0; i < variants.length; i++) {
      const attempt = new MessageAttempt();
      attempt.path = '/v2/message/v2/list';
      attempt.params = variants[i];
      list.push(attempt);
    }
    return list;
  }

  /**
   * 消息列表接口可能的参数组合。
   *
   * 第 0 种是原工程写的组合；其余分别调整家庭所有者编号、分页参数和时间戳的写法。
   * 其中「不带家庭编号」「家庭编号为字符串」这两种已经确认会被拒绝，不再列入。
   */
  private messageListVariants(homeId: string, uid: string, beginAt: number, endAt: number,
    limit: number): Record<string, Object>[] {
    const make = (): Record<string, Object> => {
      const params: Record<string, Object> = {};
      params['begin_at'] = beginAt;
      params['end_at'] = endAt;
      params['limit'] = limit;
      params['page_id'] = 0;
      params['stick'] = false;
      params['home_id'] = Number(homeId);
      return params;
    };
    const list: Record<string, Object>[] = [];
    // 0：原工程的写法
    list.push(make());
    // 1~4：附带家庭所有者编号的几种参数名
    const withOwnerUid = make();
    withOwnerUid['owner_uid'] = uid;
    list.push(withOwnerUid);
    const withUid = make();
    if (uid.length > 0) {
      withUid['uid'] = Number(uid);
    }
    list.push(withUid);
    const withHomeOwner = make();
    if (uid.length > 0) {
      withHomeOwner['home_owner'] = Number(uid);
    }
    list.push(withHomeOwner);
    const withOwnerId = make();
    if (uid.length > 0) {
      withOwnerId['owner_id'] = Number(uid);
    }
    list.push(withOwnerId);
    // 5~7：分页参数的写法
    const numericStick = make();
    numericStick['stick'] = 0;
    list.push(numericStick);
    const stringPage = make();
    stringPage['page_id'] = '0';
    list.push(stringPage);
    const noPage: Record<string, Object> = {};
    noPage['begin_at'] = beginAt;
    noPage['end_at'] = endAt;
    noPage['limit'] = limit;
    noPage['home_id'] = Number(homeId);
    list.push(noPage);
    // 8~9：时间戳的写法
    const milliSeconds = make();
    milliSeconds['begin_at'] = beginAt * 1000;
    milliSeconds['end_at'] = endAt * 1000;
    list.push(milliSeconds);
    const fromBeginning = make();
    fromBeginning['begin_at'] = 0;
    list.push(fromBeginning);
    // 10：时间范围取最近一天
    const oneDay = make();
    oneDay['begin_at'] = endAt - 24 * 3600;
    list.push(oneDay);
    return list;
  }

  /**
   * 从消息列表接口的返回内容里解析出消息。
   *
   * 返回内容的结构没有资料可查，这里兼容几种常见的形态：
   * 直接是数组的；放在 groups、messages、list、msg_list、items、records 等字段里的数组的；
   * 以及按组嵌套（每组再有一个 list）的。每一条消息的标题、正文和时间也按多种字段名读取。
   */
  private parseMessageList(result: Record<string, Object>): MijiaMessageItem[] {
    const items: MijiaMessageItem[] = [];
    this.collectMessages(result, 0, items);
    return items;
  }

  /** 递归地在返回内容里查找消息，最多向下找 4 层 */
  private collectMessages(node: Object, depth: number, items: MijiaMessageItem[]): void {
    if (depth > 4 || node === undefined || node === null || !(node instanceof Object)) {
      return;
    }
    if (node instanceof Array) {
      for (let i = 0; i < node.length; i++) {
        const entry: Object = node[i];
        if (entry instanceof Object && !(entry instanceof Array)) {
          const item = this.parseMessageItem(entry as Record<string, Object>);
          if (item !== null) {
            items.push(item);
          }
        }
      }
      return;
    }
    const obj = node as Record<string, Object>;
    const keys = Object.keys(obj);
    for (let i = 0; i < keys.length; i++) {
      const key = keys[i];
      const value = obj[key];
      if (key === 'code' || key === 'message' || key === 'desc' || key === 'result') {
        continue;
      }
      if (value instanceof Array || (value instanceof Object && typeof value === 'object')) {
        this.collectMessages(value, depth + 1, items);
      }
    }
  }

  /** 把一条消息的各个字段读出来；既没有标题也没有正文的条目视为不是消息 */
  private parseMessageItem(raw: Record<string, Object>): MijiaMessageItem | null {
    let title = this.firstText(raw, ['title', 'name', 'subject']);
    let desc = this.firstText(raw, ['desc', 'description', 'content', 'body', 'summary', 'text']);
    // 标题和正文也可能以 JSON 字符串的形式放在 content、data、ext 等字段里
    const wrappers: string[] = ['content', 'data', 'ext', 'extra', 'payload', 'info'];
    for (let i = 0; i < wrappers.length; i++) {
      const inner = this.readObject(raw[wrappers[i]]);
      if (inner === null) {
        continue;
      }
      if (title.length === 0) {
        title = this.firstText(inner, ['title', 'name', 'subject']);
      }
      if (desc.length === 0) {
        desc = this.firstText(inner, ['desc', 'description', 'content', 'body', 'summary', 'text']);
      }
    }
    if (title.length === 0 && desc.length === 0) {
      return null;
    }
    const item: MijiaMessageItem = {
      messageId: this.firstText(raw, ['id', 'msg_id', 'message_id', 'uid']),
      title: title.length > 0 ? title : desc,
      desc: title.length > 0 ? desc : '',
      time: this.firstNumber(raw, ['time', 'create_time', 'timestamp', 'msg_time', 'created_at', 'ts']),
      model: this.firstText(raw, ['model', 'device_model']),
      did: this.firstText(raw, ['did', 'device_id', 'dids'])
    };
    return item;
  }

  /** 依次读取几个字段里第一个非空的文字 */
  private firstText(raw: Record<string, Object>, keys: string[]): string {
    for (let i = 0; i < keys.length; i++) {
      const value = raw[keys[i]];
      if (value === undefined || value === null) {
        continue;
      }
      const text = this.textOf(value);
      if (text.length > 0 && text.trim().length > 0) {
        // 有些字段里放的是 JSON 字符串，试着取出其中的文字
        const inner = this.readObject(value);
        if (inner !== null) {
          const innerText = this.firstText(inner, ['title', 'desc', 'description', 'content', 'text', 'body']);
          if (innerText.length > 0) {
            return innerText;
          }
        }
        return text.trim();
      }
      if (typeof value === 'number' && keys[i] !== 'id' && keys[i] !== 'did') {
        return String(value);
      }
    }
    return '';
  }

  /** 依次读取几个字段里第一个数值 */
  private firstNumber(raw: Record<string, Object>, keys: string[]): number {
    for (let i = 0; i < keys.length; i++) {
      const value = raw[keys[i]];
      if (typeof value === 'number') {
        return Number(value);
      }
      const text = this.textOf(value);
      if (text.length > 0) {
        const parsed = Number(text);
        if (!Number.isNaN(parsed)) {
          return parsed;
        }
      }
    }
    return 0;
  }

  /** 把一个字段读成对象：本身就是对象，或者是对象的 JSON 字符串 */
  private readObject(value: Object | undefined): Record<string, Object> | null {
    if (value === undefined || value === null) {
      return null;
    }
    // 先判断是不是字符串：这种语言里对一个「对象」类型的值做完类型判断后，不能再当字符串使用，
    // 所以统一用 String() 转换后再判断内容
    const text = this.textOf(value);
    if (text.length > 0 && text.trim().charAt(0) === String.fromCharCode(123)) {
      try {
        const parsed = JSON.parse(text) as Object;
        if (parsed instanceof Object && !(parsed instanceof Array)) {
          return parsed as Record<string, Object>;
        }
      } catch (err) {
        return null;
      }
      return null;
    }
    if (value instanceof Object && !(value instanceof Array)) {
      return value as Record<string, Object>;
    }
    return null;
  }

  /** 值是字符串时返回这个字符串，否则返回空串 */
  private textOf(value: Object): string {
    return typeof value === 'string' ? String(value) : '';
  }

  async getConsumableItems(homeId: string, ownerId: string): Promise<MijiaConsumableItem[]> {
    const data: MijiaConsumableItemsRequest = {
      home_id: Number(homeId),
      owner_id: Number(ownerId),
      filter_ignore: true
    };
    const result = await this.request('/v2/home/standard_consumable_items', data);
    const groupsRaw = result['items'];
    if (!(groupsRaw instanceof Array)) {
      return [];
    }
    const items: MijiaConsumableItem[] = [];
    const seenDids: string[] = [];
    for (let g = 0; g < groupsRaw.length; g++) {
      const groupRaw: Object = groupsRaw[g];
      if (!(groupRaw instanceof Object) || groupRaw instanceof Array) {
        continue;
      }
      const group = groupRaw as Record<string, Object>;
      const consumesRaw = group['consumes_data'];
      if (!(consumesRaw instanceof Array)) {
        continue;
      }
      for (let i = 0; i < consumesRaw.length; i++) {
        this.appendConsumableEntry(consumesRaw[i] as Object, items, seenDids);
      }
    }
    return items;
  }

  private appendConsumableEntry(raw: Object, items: MijiaConsumableItem[], seenDids: string[]): void {
    if (!(raw instanceof Object) || raw instanceof Array) {
      return;
    }
    const entry = raw as Record<string, Object>;
    const did = asString(entry['did']);
    if (did.length > 0 && seenDids.indexOf(did) >= 0) {
      return;
    }
    const detailEntries: Record<string, Object>[] = [];
    const detailsRaw = entry['details'];
    if (detailsRaw instanceof Array) {
      for (let j = 0; j < detailsRaw.length; j++) {
        const detail: Object = detailsRaw[j];
        if (detail instanceof Object && !(detail instanceof Array)) {
          detailEntries.push(detail as Record<string, Object>);
        }
      }
    } else if (detailsRaw instanceof Object) {
      detailEntries.push(detailsRaw as Record<string, Object>);
    }
    const details = parseConsumableDetails(detailEntries);
    if (did.length > 0) {
      seenDids.push(did);
    }
    items.push({
      did: did,
      name: asString(entry['name']),
      model: asString(entry['model']),
      details: details
    });
  }

  async getScenes(homeId: string): Promise<XiaomiScene[]> {
    const ownerUid = await this.getHomeOwner(homeId);
    const data: MijiaSceneListRequest = {
      app_version: 12,
      get_type: 2,
      home_id: homeId,
      owner_uid: ownerUid
    };
    const result = await this.request(
      '/appgateway/miot/appsceneservice/AppSceneService/GetSimpleSceneList', data);
    const scenes: XiaomiScene[] = [];
    const seenSceneIds: string[] = [];
    const appendSceneList = (value: Object | undefined, sceneType: string): void => {
      if (!(value instanceof Array)) {
        return;
      }
      for (let i = 0; i < value.length; i++) {
        const raw = value[i] as Record<string, Object>;
        const scene = parseXiaomiScene(raw, sceneType);
        if (scene.sceneId.length === 0 || seenSceneIds.indexOf(scene.sceneId) >= 0) {
          continue;
        }
        seenSceneIds.push(scene.sceneId);
        scene.homeId = homeId;
        scenes.push(scene);
      }
    };
    appendSceneList(result['manual_scene_info_list'], 'manual');
    appendSceneList(result['auto_scene_info_list'], 'auto');
    return scenes;
  }

  async runScene(sceneId: string, homeId: string): Promise<Record<string, Object>> {
    const ownerUid = await this.getHomeOwner(homeId);
    const data: MijiaSceneRunRequest = {
      scene_id: sceneId,
      scene_type: 1,
      home_id: homeId,
      owner_uid: ownerUid
    };
    return this.request('/appgateway/miot/appsceneservice/AppSceneService/NewRunScene', data);
  }

  async getHomeOwner(homeId: string): Promise<string> {
    const homes = await this.getHomes();
    for (let i = 0; i < homes.length; i++) {
      if (homes[i].homeId === homeId) {
        return homes[i].uid;
      }
    }
    throw new XiaomiCloudError(`home not found: ${homeId}`);
  }

  private requestHeaders(): Record<string, string> {
    const countryCode = this.auth.locale.includes('_')
      ? this.auth.locale.split('_')[1]
      : 'CN';
    return {
      'User-Agent': this.auth.userAgent,
      'accept-encoding': 'identity',
      'Content-Type': 'application/x-www-form-urlencoded',
      'miot-accept-encoding': 'identity',
      'miot-encrypt-algorithm': 'ENCRYPT-RC4',
      'x-xiaomi-protocal-flag-cli': 'PROTOCAL-HTTP2',
      'Cookie': `cUserId=${this.auth.cUserId};` +
        `yetAnotherServiceToken=${this.auth.serviceToken};` +
        `serviceToken=${this.auth.serviceToken};` +
        `channel=MI_APP_STORE;` +
        `countryCode=${countryCode};` +
        `PassportDeviceId=${this.auth.deviceId};` +
        `locale=${this.auth.locale}`
    };
  }

  /** 复制一组请求参数 */
  private static copyParams(source: Record<string, Object>): Record<string, Object> {
    const copy: Record<string, Object> = {};
    const keys = Object.keys(source);
    for (let i = 0; i < keys.length; i++) {
      copy[keys[i]] = source[keys[i]];
    }
    return copy;
  }

  private parseResponse(
    response: XiaomiHttpResponse,
    ssecurity: string,
    nonce: string
  ): Object {
    if (response.status !== 200) {
      throw new XiaomiCloudError(`mijia api status ${response.status}`, response.status);
    }
    if (response.body.trim().toLowerCase().includes('invalid token')) {
      throw new XiaomiCloudError('Mijia API returned Invalid Token');
    }
    let parsed: Object | undefined;
    try {
      parsed = JSON.parse(response.body) as Object;
    } catch (err) {
      parsed = undefined;
    }
    if (parsed === undefined) {
      const decrypted = decryptMijiaRc4(
        getSignedMijiaNonce(ssecurity, nonce),
        response.body
      );
      const plainText = new util.TextDecoder('utf-8').decode(decrypted);
      if (plainText.trim().toLowerCase().includes('invalid token')) {
        throw new XiaomiCloudError('Mijia API returned Invalid Token');
      }
      try {
        parsed = JSON.parse(plainText) as Object;
      } catch (err) {
        throw new XiaomiCloudError(`Mijia API returned non-JSON response: ${plainText.trim().slice(0, 80)}`);
      }
    }
    if (parsed === null || parsed === undefined) {
      throw new XiaomiCloudError('empty mijia api response');
    }
    const obj = parsed as Record<string, Object>;
    if (asNumber(obj['code']) !== 0 || obj['result'] === undefined) {
      // 把服务器返回的内容记入日志（Logger 会隐藏令牌等敏感字段），便于排查参数问题
      Logger.warn('mijia api returned an error: %{public}s', JSON.stringify(obj).slice(0, 400));
      throw new XiaomiCloudError(asString(obj['message'] ?? obj['desc'] ?? 'mijia api error'));
    }
    return obj['result'];
  }
}

interface MijiaHomeDeviceRequest {
  home_owner: number;
  home_id: number;
  limit: number;
  start_did: string;
  get_split_device: boolean;
  support_smart_home: boolean;
  get_cariot_device: boolean;
  get_third_device: boolean;
}

interface MijiaHomeListRequest {
  fg: boolean;
  fetch_share: boolean;
  fetch_share_dev: boolean;
  fetch_cariot: boolean;
  limit: number;
  app_ver: number;
  plat_form: number;
}

interface MijiaPropertyGetRequest {
  params: Object[];
  datasource: number;
}

interface MijiaPropertySetRequest {
  params: Object[];
}

interface MijiaActionRequest {
  params: Object;
}

/** 消息列表接口的一次尝试：接口地址加上一组参数 */
class MessageAttempt {
  path: string = '';
  params: Record<string, Object> = {};
}

interface MijiaCheckNewMsgRequest {
  begin_at: number;
}

export interface MijiaMessageItem {
  messageId: string;
  title: string;
  desc: string;
  time: number;
  model: string;
  did: string;
}

interface MijiaConsumableItemsRequest {
  home_id: number;
  owner_id: number;
  filter_ignore: boolean;
}

export interface MijiaConsumableDetail {
  name: string;
  percent: number;
  remainText: string;
}

export interface MijiaConsumableItem {
  did: string;
  name: string;
  model: string;
  details: MijiaConsumableDetail[];
}

function parseConsumableDetailName(obj: Record<string, Object>): string {
  const description = asString(obj['description']);
  if (description.length > 0) {
    return description;
  }
  const consumableType = asString(obj['consumable_type']);
  if (consumableType.length > 0) {
    return consumableType;
  }
  const typeName = asString(obj['type_name']);
  if (typeName.length > 0) {
    return typeName;
  }
  return asString(obj['name']);
}

function parseConsumableNumber(raw: Object | undefined): number {
  if (typeof raw === 'number') {
    return raw;
  }
  if (typeof raw === 'string' && raw.length > 0) {
    const parsed = Number(raw);
    if (!Number.isNaN(parsed)) {
      return parsed;
    }
  }
  return -1;
}

function parseConsumableDetails(entries: Record<string, Object>[]): MijiaConsumableDetail[] {
  const results: MijiaConsumableDetail[] = [];
  for (let i = 0; i < entries.length; i++) {
    const obj = entries[i];
    const name = parseConsumableDetailName(obj);
    if (name.length === 0) {
      continue;
    }
    let percent = parseConsumableNumber(obj['value']);
    if (percent < 0) {
      const percentRaw = obj['left_percent'] !== undefined ? obj['left_percent'] : obj['percent'];
      if (typeof percentRaw === 'number') {
        percent = percentRaw;
      }
    }
    let remainText = '';
    const leftHours = parseConsumableNumber(obj['left_time']);
    const leftDayRaw = obj['left_day'];
    if (leftHours > 0) {
      remainText = `剩余约 ${Math.max(1, Math.round(leftHours / 24))} 天`;
    } else if (typeof leftDayRaw === 'number' && leftDayRaw > 0) {
      remainText = `剩余约 ${leftDayRaw} 天`;
    }
    results.push({
      name: name,
      percent: percent,
      remainText: remainText
    });
  }
  return results;
}

interface MijiaSceneListRequest {
  app_version: number;
  get_type: number;
  home_id: string;
  owner_uid: string;
}

interface MijiaSceneRunRequest {
  scene_id: string;
  scene_type: number;
  home_id: string;
  owner_uid: string;
}

interface MijiaStatisticsRequest {
  did: string;
  key: string;
  data_type: string;
  limit: number;
  time_start: number;
  time_end: number;
}
