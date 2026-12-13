/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/**
 * 「环境卡」（2×2）的卡片页面。
 *
 * 显示室内温度、湿度和空气质量，右上角是数据的更新时间。点按卡片进入应用查看明细。
 * 数据由应用在读取「信息」页时发布，卡片服务整理后传入。
 * 文件顶层的变量在所有卡片页面之间不能重名，所以这里带上卡片名称作为前缀。
 */
const environmentCardStorage: LocalStorage = new LocalStorage();

@Entry
@Component
struct EnvironmentCard {
  @LocalStorageProp('state') state: string = 'loading';
  @LocalStorageProp('temperature') temperature: string = '--';
  @LocalStorageProp('temperatureUnit') temperatureUnit: string = '°C';
  @LocalStorageProp('humidity') humidity: string = '--';
  @LocalStorageProp('airText') airText: string = '--';
  @LocalStorageProp('airLevel') airLevel: string = 'none';
  @LocalStorageProp('updatedText') updatedText: string = '';
  @LocalStorageProp('formId') formId: string = '';

  /** 空气质量的小圆点：绿、黄、红分别表示优、良、差 */
  private airColor(): Resource {
    if (this.airLevel === 'good') {
      return $r('app.color.card_air_good');
    }
    if (this.airLevel === 'fair') {
      return $r('app.color.card_air_fair');
    }
    return $r('app.color.card_air_poor');
  }

  /** 点按卡片：需要应用处理的状态交给应用，其余情况进入应用的「信息」页查看明细 */
  private onTap(): void {
    const params: Record<string, Object> = {};
    if (this.state === 'loggedOut') {
      params['target'] = 'quickCard';
      params['formId'] = this.formId;
      this.sendToProvider('router', params);
      return;
    }
    if (this.state === 'loading') {
      params['cmd'] = 'refresh';
      this.sendToProvider('message', params);
      return;
    }
    // 打开应用：没有数据时去查看设备，有数据时查看「信息」页的明细
    params['target'] = 'info';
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
        Text('室内环境')
          .fontSize(12)
          .fontColor($r('app.color.card_text_secondary'))
        Blank()
        Text(this.state === 'ready' ? this.updatedText : '')
          .fontSize(11)
          .fontColor($r('app.color.card_text_secondary'))
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Blank()

      if (this.state === 'ready') {
        Row() {
          Text(this.temperature)
            .fontSize(40)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.card_text'))
          Text(this.temperatureUnit)
            .fontSize(16)
            .fontColor($r('app.color.card_text_secondary'))
            .margin({ left: 2, bottom: 6 })
        }
        .alignItems(VerticalAlign.Bottom)

        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Image($r('app.media.card_ic_drop'))
              .width(16)
              .height(16)
              .fillColor($r('app.color.card_text_secondary'))
            Text(`湿度 ${this.humidity}%`)
              .fontSize(12)
              .fontColor($r('app.color.card_text_secondary'))
          }
          .alignItems(VerticalAlign.Center)

          Row({ space: 6 }) {
            Image($r('app.media.card_ic_air'))
              .width(16)
              .height(16)
              .fillColor($r('app.color.card_text_secondary'))
            Text(`空气质量 ${this.airText}`)
              .fontSize(12)
              .fontColor($r('app.color.card_text_secondary'))
            Circle()
              .width(6)
              .height(6)
              .fill(this.airColor())
          }
          .alignItems(VerticalAlign.Center)
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ top: 12 })
      } else {
        Column({ space: 6 }) {
          Text(this.state === 'loggedOut' ? '登录后查看环境数据' : '暂无环境数据')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.card_text'))
          Text(this.state === 'loading' ? '正在读取…'
            : (this.state === 'loggedOut' ? '点此登录后使用' : '添加温湿度传感器后在这里显示'))
            .fontSize(12)
            .fontColor($r('app.color.card_text_secondary'))
            .maxLines(2)
        }
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .onClick((): void => {
      this.onTap();
    })
  }
}
