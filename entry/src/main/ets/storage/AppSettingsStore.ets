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

import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

const STORE_NAME = 'miha_settings';

export class AppSettingsStore {
  private static prefs: preferences.Preferences | null = null;

  /**
   * 初始化设置存储。
   *
   * 参数类型是基础的 Context：界面能力、卡片服务等各类上下文都能传入。
   * （桌面卡片服务拿到的不是界面能力的上下文，这里不能只收 UIAbilityContext。）
   */
  static init(context: common.Context): void {
    if (AppSettingsStore.prefs === null) {
      AppSettingsStore.prefs = preferences.getPreferencesSync(context, {
        name: STORE_NAME
      });
    }
  }

  /**
   * 丢弃内存里的副本，下一次 init 会重新从文件读取。
   *
   * 卡片服务与应用可能不在同一个进程，各自持有一份设置缓存：应用里刚选好的
   * 「桌面卡片设备」要等卡片服务重新读文件后才可见。写入都是即时落盘的，
   * 所以丢弃缓存不会丢失数据。
   */
  static async reloadFromDisk(context: common.Context): Promise<void> {
    try {
      await preferences.removePreferencesFromCache(context, {
        name: STORE_NAME
      });
    } catch (err) {
      // 文件尚未创建等情况下去掉缓存会报错，此时内存里也没有可用副本，按未初始化处理即可
    }
    AppSettingsStore.prefs = null;
  }

  private static store(): preferences.Preferences {
    if (AppSettingsStore.prefs === null) {
      throw new Error('settings store not initialized');
    }
    return AppSettingsStore.prefs;
  }

  static has(key: string): boolean {
    return AppSettingsStore.store().hasSync(key);
  }

  static getAll(): Record<string, Object> {
    return AppSettingsStore.store().getAllSync() as Record<string, Object>;
  }

  static getBoolean(key: string, defaultValue: boolean): boolean {
    const value = AppSettingsStore.store().getSync(key, defaultValue);
    return typeof value === 'boolean' ? value : defaultValue;
  }

  static getString(key: string, defaultValue: string): string {
    const value = AppSettingsStore.store().getSync(key, defaultValue);
    return typeof value === 'string' ? value : defaultValue;
  }

  static getNumber(key: string, defaultValue: number): number {
    const value = AppSettingsStore.store().getSync(key, defaultValue);
    return typeof value === 'number' ? value : defaultValue;
  }

  static getStringArray(key: string, defaultValue: string[]): string[] {
    const raw = AppSettingsStore.getString(key, '');
    if (raw.length === 0) {
      return defaultValue.slice();
    }
    try {
      const parsed = JSON.parse(raw) as Object;
      if (parsed instanceof Array) {
        return parsed.map((item: Object) => String(item));
      }
    } catch (err) {
    }
    return defaultValue.slice();
  }

  static setBoolean(key: string, value: boolean): void {
    AppSettingsStore.store().putSync(key, value);
    AppSettingsStore.store().flushSync();
  }

  static setString(key: string, value: string): void {
    AppSettingsStore.store().putSync(key, value);
    AppSettingsStore.store().flushSync();
  }

  static setNumber(key: string, value: number): void {
    AppSettingsStore.store().putSync(key, value);
    AppSettingsStore.store().flushSync();
  }

  static setStringArray(key: string, value: string[]): void {
    AppSettingsStore.setString(key, JSON.stringify(value));
  }

  static delete(key: string): void {
    AppSettingsStore.store().deleteSync(key);
    AppSettingsStore.store().flushSync();
  }
}
