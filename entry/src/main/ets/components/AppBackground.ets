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

import { isApi26OrAbove } from '../utils/SystemMaterial';

@Component
export struct AppBackground {
  @StorageProp('backgroundImage') wallpaperImage: string = '';
  @StorageProp('autoMultiColumn') autoMultiColumn: boolean = false;
  @StorageProp('immersiveLightEnabled') immersiveLightEnabled: boolean = false;
  @StorageProp('isDarkMode') isDarkMode: boolean = false;

  /**
   * 沉浸光感开启且没有设置自定义背景时，页面底色改为很淡的渐变。
   *
   * 光感材质靠折射卡片背后的内容产生效果，页面底色是纯色时效果很不明显；
   * 渐变只有很淡的色彩变化，不影响文字的对比度。
   */
  private useGradientBackground(): boolean {
    return this.wallpaperImage.length === 0 && this.immersiveLightEnabled && !this.autoMultiColumn &&
      isApi26OrAbove();
  }

  build() {
    if (this.wallpaperImage.length > 0 && !this.autoMultiColumn) {
      Image(this.wallpaperImage)
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .expandSafeArea([SafeAreaType.SYSTEM],
          [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    } else if (this.useGradientBackground()) {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          direction: GradientDirection.Bottom,
          angle: 160,
          colors: this.isDarkMode
            ? [['#12211C', 0], ['#0E0E10', 0.5], ['#17130F', 1]]
            : [['#DDEFE5', 0], ['#F0F3F6', 0.5], ['#F7F1E8', 1]]
        })
        .expandSafeArea([SafeAreaType.SYSTEM],
          [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
        .hitTestBehavior(HitTestMode.None)
    }
  }
}
