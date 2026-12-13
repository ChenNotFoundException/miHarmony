/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/** 全部设备卡里显示的一台设备 */
class DeviceGridCardItem {
  did: string = '';
  name: string = '';
  icon: string = 'generic';
  tone: string = 'neutral';
  on: boolean = false;
  offline: boolean = false;
}

/**
 * 「设备网格卡」（4×4）的卡片页面。
 *
 * 上方是标题、数量说明和全部开关；下方是 3 行 × 4 列的常用设备，点一台的图标即切换这台设备。
 * 最多显示 11 台，设备更多时最后一个位置是「更多」，点按进入应用首页；点标题区域进入应用，
 * 选择这张卡片要显示的设备。
 * 没有单独选过设备时，显示哪些设备由应用发布的常用设备清单决定；卡片服务负责读取状态和执行切换。
 * 文件顶层的变量在所有卡片页面之间不能重名，所以这里带上卡片名称作为前缀。
 */
const deviceGridCardStorage: LocalStorage = new LocalStorage();

@Entry
@Component
struct DeviceGridCard {
  @LocalStorageProp('statusText') statusText: string = '';
  @LocalStorageProp('masterState') masterState: string = 'off';
  @LocalStorageProp('devices') devices: string = '';
  @LocalStorageProp('state') state: string = 'loading';
  @LocalStorageProp('formId') formId: string = '';
  /** 常用设备多于 11 台时为 'true'，最后一个位置显示「更多」 */
  @LocalStorageProp('more') more: string = 'false';

  /** 解析卡片服务传来的设备清单 */
  private items(): DeviceGridCardItem[] {
    if (this.devices.length === 0) {
      return [];
    }
    try {
      return JSON.parse(this.devices) as DeviceGridCardItem[];
    } catch (err) {
      return [];
    }
  }

  /** 点按卡片上任何位置时的统一处理：需要应用处理的状态交给应用，读取失败时重新读取 */
  private onStateTap(): boolean {
    const params: Record<string, Object> = {};
    if (this.state === 'unbound' || this.state === 'loggedOut') {
      params['target'] = 'quickCard';
      params['formId'] = this.formId;
      this.sendToProvider('router', params);
      return true;
    }
    if (this.state === 'error' || this.state === 'loading') {
      params['cmd'] = 'refresh';
      this.sendToProvider('message', params);
      return true;
    }
    if (this.state === 'empty') {
      // 还没有可以开关的设备：进入应用首页查看
      this.sendToProvider('router', params);
      return true;
    }
    return false;
  }

  /** 点按全部开关 */
  private onMasterTap(): void {
    if (this.onStateTap()) {
      return;
    }
    const params: Record<string, Object> = {};
    params['cmd'] = 'toggleAll';
    // 界面先按点按后的状态显示，卡片服务读到设备的真实状态后再刷新
    const allOn = this.masterState === 'on';
    const items = this.items();
    for (let i = 0; i < items.length; i++) {
      items[i].on = !allOn;
    }
    this.devices = JSON.stringify(items);
    this.masterState = allOn ? 'off' : 'on';
    this.sendToProvider('message', params);
  }

  /** 点按一台设备：切换这台设备的开关 */
  private onItemTap(index: number): void {
    if (this.onStateTap()) {
      return;
    }
    const items = this.items();
    if (index < 0 || index >= items.length || items[index].offline) {
      return;
    }
    const params: Record<string, Object> = {};
    params['cmd'] = 'toggle';
    params['did'] = items[index].did;
    // 界面先按点按后的状态显示，卡片服务读到设备的真实状态后再刷新
    items[index].on = !items[index].on;
    this.devices = JSON.stringify(items);
    this.sendToProvider('message', params);
  }

  /** 点按标题区域：进入应用，选择这张卡片要显示的设备 */
  private onTitleTap(): void {
    if (this.onStateTap()) {
      return;
    }
    const params: Record<string, Object> = {};
    params['target'] = 'quickCard';
    params['formId'] = this.formId;
    // 带上卡片类型：应用的记录里即使没有这张卡片，也能按正确的类型打开选择面板
    params['cardKind'] = 'grid';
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

  private iconSource(icon: string): Resource {
    if (icon === 'light') {
      return $r('app.media.card_ic_light');
    }
    if (icon === 'cool') {
      return $r('app.media.card_ic_cool');
    }
    if (icon === 'plug') {
      return $r('app.media.card_ic_plug');
    }
    if (icon === 'fresh') {
      return $r('app.media.card_ic_fresh');
    }
    if (icon === 'tech') {
      return $r('app.media.card_ic_tech');
    }
    if (icon === 'curtain') {
      return $r('app.media.card_ic_curtain');
    }
    return $r('app.media.card_ic_generic');
  }

  /** 设备开启时图标用设备类型的颜色 */
  private toneColor(tone: string): Resource {
    if (tone === 'light') {
      return $r('app.color.card_tone_light');
    }
    if (tone === 'cool') {
      return $r('app.color.card_tone_cool');
    }
    if (tone === 'fresh') {
      return $r('app.color.card_tone_fresh');
    }
    if (tone === 'tech') {
      return $r('app.color.card_tone_tech');
    }
    return $r('app.color.card_tone_neutral');
  }

  /** 设备开启时图标底座的淡色 */
  private toneSoft(tone: string): Resource {
    if (tone === 'light') {
      return $r('app.color.card_tone_light_soft');
    }
    if (tone === 'cool') {
      return $r('app.color.card_tone_cool_soft');
    }
    if (tone === 'fresh') {
      return $r('app.color.card_tone_fresh_soft');
    }
    if (tone === 'tech') {
      return $r('app.color.card_tone_tech_soft');
    }
    return $r('app.color.card_tone_neutral_soft');
  }

  private statusColor(): Resource {
    if (this.state === 'error') {
      return $r('app.color.card_error');
    }
    return $r('app.color.card_text_secondary');
  }

  /** 全部开关：滑块位置随状态变化，部分开启时停在中间并带一条短横线 */
  @Builder
  masterSwitch() {
    Stack({ alignContent: this.masterState === 'on' ? Alignment.End
      : (this.masterState === 'partial' ? Alignment.Center : Alignment.Start) }) {
      Row()
        .width(36)
        .height(22)
        .borderRadius(11)
        .backgroundColor(this.masterState === 'off' ? $r('app.color.card_track_off') : $r('app.color.card_accent'))
      if (this.masterState === 'partial') {
        Row()
          .width(24)
          .height(4)
          .borderRadius(2)
          .backgroundColor(Color.White)
          .opacity(0.5)
      }
      Circle()
        .width(16)
        .height(16)
        .fill(Color.White)
        .margin({ left: 3, right: 3 })
    }
    .width(36)
    .height(22)
  }

  /** 一台设备：圆形图标加名称。外层把点按范围扩大到 44×48，方便点中 */
  @Builder
  deviceItem(index: number) {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        Stack() {
          Image(this.iconSource(this.items().length > index ? this.items()[index].icon : 'generic'))
            .width(22)
            .height(22)
            .fillColor(this.items().length > index && this.items()[index].on
              ? this.toneColor(this.items()[index].tone) : $r('app.color.card_text_secondary'))
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor(this.items().length > index && this.items()[index].on
          ? this.toneSoft(this.items()[index].tone) : $r('app.color.card_soft'))
        Text(this.items().length > index ? this.items()[index].name : '')
          .fontSize(11)
          .fontColor($r('app.color.card_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width(64)
          .margin({ top: 6 })
          .textAlign(TextAlign.Center)
      }
      .alignItems(HorizontalAlign.Center)
    }
    .width(64)
    .height(66)
    .opacity(this.items().length > index && this.items()[index].offline ? 0.4 : 1)
    .onClick((): void => {
      this.onItemTap(index);
    })
  }

  /** 「更多」：设备超过 11 台时占最后一个位置，点按进入应用首页 */
  @Builder
  moreItem() {
    if (this.more === 'true') {
      Column() {
        Stack() {
          Image($r('app.media.card_ic_more'))
            .width(22)
            .height(22)
            .fillColor($r('app.color.card_text_secondary'))
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor($r('app.color.card_soft'))
        Text('更多')
          .fontSize(11)
          .fontColor($r('app.color.card_text'))
          .margin({ top: 6 })
      }
      .alignItems(HorizontalAlign.Center)
      .width(64)
      .onClick((): void => {
        this.onTitleTap();
      })
    }
  }

  build() {
    Column() {
      Row() {
        Column({ space: 2 }) {
          Text('全部设备')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.card_text'))
          Text(this.statusText)
            .fontSize(12)
            .fontColor(this.statusColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // 全部开关：外层透明区域把点按范围扩大到 44×44
        Stack({ alignContent: Alignment.Center }) {
          this.masterSwitch()
        }
        .width(44)
        .height(44)
        .onClick((): void => {
          this.onMasterTap();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .onClick((): void => {
        this.onTitleTap();
      })

      Blank()

      Row() {
        this.deviceItem(0)
        this.deviceItem(1)
        this.deviceItem(2)
        this.deviceItem(3)
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Top)

      Blank()

      Row() {
        this.deviceItem(4)
        this.deviceItem(5)
        this.deviceItem(6)
        this.deviceItem(7)
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Top)

      Blank()

      Row() {
        this.deviceItem(8)
        this.deviceItem(9)
        this.deviceItem(10)
        this.moreItem()
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
  }
}
