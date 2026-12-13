/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * Copyright (C) 2026 miharmony 项目开发者
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/**
 * 「设备开关卡」（2×2）的卡片页面。
 *
 * 布局与首页的设备卡片一致：图标在左上角，电源按钮在右上角，名称和状态文字在下方。
 * 点按电源按钮切换设备的开关；点按卡片上其余的区域不会切换开关，
 * 而是进入应用里这台设备的详情页。数据与交互都通过卡片服务（QuickSwitchFormAbility）完成。
 */
const deviceSwitchCardStorage: LocalStorage = new LocalStorage();

@Entry
@Component
struct DeviceSwitchCard {
  @LocalStorageProp('deviceName') deviceName: string = '选择设备';
  @LocalStorageProp('statusText') statusText: string = '';
  @LocalStorageProp('isOn') isOn: string = 'false';
  @LocalStorageProp('state') state: string = 'loading';
  @LocalStorageProp('icon') icon: string = 'generic';
  @LocalStorageProp('tone') tone: string = 'neutral';
  /** 这张卡片的编号，由卡片服务带入；跳转到应用时原样带回 */
  @LocalStorageProp('formId') formId: string = '';
  /** 这台设备的编号，由卡片服务带入；跳转到应用的设备详情页时使用 */
  @LocalStorageProp('deviceId') deviceId: string = '';

  private deviceOn(): boolean {
    return this.isOn === 'true';
  }

  /** 设备可以正常控制：已读到设备的状态（开或关） */
  private controllable(): boolean {
    return this.state === 'on' || this.state === 'off';
  }

  /** 需要进入应用处理的状态：卡片还没有绑定设备、未登录 */
  private needOpenApp(): boolean {
    return this.state === 'unbound' || this.state === 'loggedOut';
  }

  /** 电源按钮置灰的状态：还没有绑定设备、未登录、设备离线 */
  private powerDisabled(): boolean {
    return this.needOpenApp() || this.state === 'offline';
  }

  private iconSource(): Resource {
    if (this.icon === 'light') {
      return $r('app.media.card_ic_light');
    }
    if (this.icon === 'cool') {
      return $r('app.media.card_ic_cool');
    }
    if (this.icon === 'plug') {
      return $r('app.media.card_ic_plug');
    }
    if (this.icon === 'fresh') {
      return $r('app.media.card_ic_fresh');
    }
    if (this.icon === 'tech') {
      return $r('app.media.card_ic_tech');
    }
    if (this.icon === 'curtain') {
      return $r('app.media.card_ic_curtain');
    }
    return $r('app.media.card_ic_generic');
  }

  /** 设备开启时图标用设备类型的颜色，其余时候为灰色 */
  private iconTint(): Resource {
    if (!this.deviceOn()) {
      return $r('app.color.card_text_secondary');
    }
    if (this.tone === 'light') {
      return $r('app.color.card_tone_light');
    }
    if (this.tone === 'cool') {
      return $r('app.color.card_tone_cool');
    }
    if (this.tone === 'fresh') {
      return $r('app.color.card_tone_fresh');
    }
    if (this.tone === 'tech') {
      return $r('app.color.card_tone_tech');
    }
    return $r('app.color.card_tone_neutral');
  }

  /** 图标下面那层圆形底色：开启时是设备色调的淡色，关闭时为中性灰 */
  private iconBackground(): Resource {
    if (!this.deviceOn()) {
      return $r('app.color.card_soft');
    }
    if (this.tone === 'light') {
      return $r('app.color.card_tone_light_soft');
    }
    if (this.tone === 'cool') {
      return $r('app.color.card_tone_cool_soft');
    }
    if (this.tone === 'fresh') {
      return $r('app.color.card_tone_fresh_soft');
    }
    if (this.tone === 'tech') {
      return $r('app.color.card_tone_tech_soft');
    }
    return $r('app.color.card_tone_neutral_soft');
  }

  private statusColor(): Resource {
    if (this.deviceOn()) {
      return $r('app.color.card_accent');
    }
    if (this.state === 'error') {
      return $r('app.color.card_error');
    }
    return $r('app.color.card_text_secondary');
  }

  /**
   * 点按电源按钮。这是卡片上唯一会切换设备开关的区域。
   * 界面先按点按后的状态显示，卡片服务读到设备的真实状态后再刷新。
   */
  private onPowerTap(): void {
    if (this.controllable()) {
      const params: Record<string, Object> = {};
      params['cmd'] = 'toggle';
      this.isOn = this.deviceOn() ? 'false' : 'true';
      this.statusText = this.deviceOn() ? '已开启' : '已关闭';
      this.sendToProvider('message', params);
      return;
    }
    this.onOtherTap();
  }

  /** 点按电源按钮以外的区域：不会切换设备开关 */
  private onCardTap(): void {
    if (this.needOpenApp()) {
      // 带上目标页面和卡片编号，应用打开后会直接弹出这张卡片的设备选择面板
      const params: Record<string, Object> = {};
      params['target'] = 'quickCard';
      params['formId'] = this.formId;
      this.sendToProvider('router', params);
      return;
    }
    this.onOtherTap();
  }

  /** 读取中、读取失败或设备离线时的点按：重新读取，或进入应用里这台设备的详情页查看 */
  private onOtherTap(): void {
    const params: Record<string, Object> = {};
    if (this.state === 'error' || this.state === 'loading') {
      params['cmd'] = 'refresh';
      this.sendToProvider('message', params);
      return;
    }
    params['deviceDid'] = this.deviceId;
    this.sendToProvider('router', params);
  }

  private sendToProvider(action: string, params: Record<string, Object>): void {
    const actionData: Record<string, Object> = {};
    actionData['action'] = action;
    if (action === 'router') {
      actionData['abilityName'] = 'EntryAbility';
    }
    actionData['params'] = params;
    postCardAction(this, actionData);
  }

  build() {
    Column() {
      Row() {
        Stack() {
          Image(this.iconSource())
            .width(22)
            .height(22)
            .fillColor(this.iconTint())
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor(this.iconBackground())

        // 电源按钮：外层透明区域把点按范围扩大到 44×44，方便点中
        Stack({ alignContent: Alignment.Center }) {
          // 开启时是实心圆，关闭时是描边空心圆
          Circle()
            .width(32)
            .height(32)
            .fill(this.deviceOn() ? $r('app.color.card_fill') : $r('app.color.card_track_off'))
          if (!this.deviceOn()) {
            Circle()
              .width(29)
              .height(29)
              .fill($r('app.color.card_background'))
          }
          Image($r('app.media.card_ic_generic'))
            .width(18)
            .height(18)
            .fillColor(this.deviceOn() ? $r('app.color.card_on_icon') : $r('app.color.card_text_secondary'))
        }
        .width(44)
        .height(44)
        .opacity(this.powerDisabled() ? 0.4 : 1)
        .onClick((): void => {
          this.onPowerTap();
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Top)

      Blank()

      Text(this.deviceName)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.card_text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      Text(this.statusText)
        .fontSize(12)
        .fontColor(this.statusColor())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: 4 })
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .onClick((): void => {
      this.onCardTap();
    })
  }
}
