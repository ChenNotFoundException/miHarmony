/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * Copyright (C) 2026 miharmony 项目开发者
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/**
 * 「快捷开关卡」（1×2）的卡片页面。
 *
 * 卡片里可以使用的能力是受限的：数据只能通过 LocalStorage 从卡片服务获得，
 * 与外界的交互只能通过 postCardAction 通知卡片服务或跳转到应用。
 * 这里不使用 Toggle 组件，而是用图形自己画开关，这样整张卡片都是点按范围，
 * 不会出现「点到开关」和「点到卡片」两种结果。
 */
const cardStorage: LocalStorage = new LocalStorage();

@Entry
@Component
struct QuickSwitchCard {
  @LocalStorageProp('deviceName') deviceName: string = '快捷开关';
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

  /** 需要进入应用处理的状态：卡片还没有绑定设备、未登录 */
  private needOpenApp(): boolean {
    return this.state === 'unbound' || this.state === 'loggedOut';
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

  /** 设备可以正常控制：已读到设备的状态（开或关） */
  private controllable(): boolean {
    return this.state === 'on' || this.state === 'off';
  }

  /** 开关置灰、不可切换的状态：还没有绑定设备、未登录、设备离线 */
  private switchDisabled(): boolean {
    return this.needOpenApp() || this.state === 'offline';
  }

  /**
   * 点按开关。这是卡片上唯一会切换设备开关的区域。
   * 界面先按点按后的状态显示，卡片服务读到设备的真实状态后再刷新。
   */
  private onSwitchTap(): void {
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

  /**
   * 点按开关以外的区域。这里不会切换设备开关。
   *
   * 还没有绑定设备或未登录时，进入应用选择设备或登录；
   * 其余情况交给 onOtherTap 处理（进入应用查看设备，或重新读取）。
   */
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
    Row({ space: 4 }) {
      Stack() {
        Image(this.iconSource())
          .width(20)
          .height(20)
          .fillColor(this.iconTint())
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor(this.iconBackground())

      Column() {
        Text(this.deviceName)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.card_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.statusText)
          .fontSize(11)
          .fontColor(this.statusColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      // 开关：一条轨道加一个圆点，开启时圆点在右、轨道为绿色。
      // 外面包一层 44×44 的透明区域扩大点按范围，方便点中；
      // 这是卡片上唯一会切换设备开关的区域
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: this.deviceOn() ? Alignment.End : Alignment.Start }) {
          Row()
            .width(36)
            .height(22)
            .borderRadius(11)
            .backgroundColor(this.deviceOn() ? $r('app.color.card_accent') : $r('app.color.card_track_off'))
          Circle()
            .width(16)
            .height(16)
            .fill(Color.White)
            .margin({ left: 3, right: 3 })
        }
        .width(36)
        .height(22)
        .opacity(this.switchDisabled() ? 0.4 : 1)
      }
      .width(44)
      .height(44)
      .onClick((): void => {
        this.onSwitchTap();
      })
    }
    .width('100%')
    .height('100%')
    .padding(10)
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      this.onCardTap();
    })
  }
}
