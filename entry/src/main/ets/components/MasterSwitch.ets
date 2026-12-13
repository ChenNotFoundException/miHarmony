/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * Copyright (C) 2026 miharmony 项目开发者
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import { HwRadius } from '../utils/DesignTokens';

/**
 * 总开关（带「部分开启」中间态的拨动开关）。
 *
 * 系统的 Toggle 只有开 / 关两态。首页的「全部开关」汇总的是一组设备：
 * 全部开启 → 开，全部关闭 → 关，只有一部分开启 → 中间态。
 * 中间态下轨道是开启色、滑块停在正中并压一条短横线，一眼能看出「不是全开」。
 *
 * 点击语义：当前只要不是「全部开启」，点击就是全部开启；否则全部关闭。
 */
@Component
export struct MasterSwitch {
  /** 当前状态：'off' 全关 / 'on' 全开 / 'mixed' 部分开启 */
  @Prop state: string = 'off';
  @Prop controlEnabled: boolean = true;
  /** 开启色（一般传主题色） */
  @Prop onColor: string = '#30B566';
  /** 关闭时的轨道色 */
  @Prop offColor: string = '#D5D6DC';
  /** 点击后的目标状态：true 表示要全部开启，false 表示要全部关闭 */
  onChange: (on: boolean) => void = (): void => {
  };

  /** 滑块左偏移：关 3，中间态 12，开 21（轨道宽 44，滑块直径 20） */
  private knobOffset(): number {
    if (this.state === 'on') {
      return 21;
    }
    return this.state === 'mixed' ? 12 : 3;
  }

  private trackColor(): string {
    return this.state === 'off' ? this.offColor : this.onColor;
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      // 轨道
      Row()
        .width(44)
        .height(26)
        .borderRadius(HwRadius.pill)
        .backgroundColor(this.trackColor())
        .animation({ duration: 220, curve: Curve.EaseOut })

      // 中间态短横线：压在滑块下方，两端从滑块两侧露出来
      if (this.state === 'mixed') {
        Row()
          .width(28)
          .height(4)
          .borderRadius(2)
          .backgroundColor('#73FFFFFF')
          .margin({ left: 8 })
      }

      // 滑块
      Circle()
        .width(20)
        .height(20)
        .fill(Color.White)
        .shadow({ radius: 4, color: '#40000000', offsetX: 0, offsetY: 1 })
        .margin({ left: this.knobOffset() })
        .animation({ duration: 220, curve: Curve.EaseOut })
    }
    .width(44)
    .height(26)
    .opacity(this.controlEnabled ? 1 : 0.5)
    .onClick((): void => {
      if (this.controlEnabled) {
        this.onChange(this.state !== 'on');
      }
    })
  }
}
