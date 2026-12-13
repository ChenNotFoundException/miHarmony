/*
 * miharmony — HarmonyOS NEXT native Xiaomi Home / MIoT control client.
 *
 * Copyright (C) 2026 鸿米家（miha）项目开发者
 * Copyright (C) 2026 miharmony 项目开发者
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import { isLightDeviceText } from './DeviceSymbol';

/**
 * 设备色调。
 *
 * 米家风格里，设备「开启」时卡片会按设备类型染上一层很淡的同色渐变，
 * 图标也换成对应的彩色；关闭或状态未知时卡片是纯白（深色模式下纯深灰）、图标为灰色。
 * 分类只依据型号与名称里的关键字，与设备图标的判定口径保持一致。
 */
export enum DeviceTone {
  /** 灯具：暖光 */
  LIGHT = 'light',
  /** 空调、取暖、热水器：冷色 */
  CLIMATE = 'climate',
  /** 净化、加湿、新风、风扇：清新绿 */
  FRESH = 'fresh',
  /** 电视、音箱、摄像头、扫地机、路由器：科技紫 */
  TECH = 'tech',
  /** 其它（插座、开关、传感器等）：中性灰 */
  NEUTRAL = 'neutral'
}

/** 按设备型号与名称推断色调 */
export function deviceToneFor(model: string, name: string): DeviceTone {
  const text = `${model} ${name}`.toLowerCase();
  if (isLightDeviceText(text)) {
    return DeviceTone.LIGHT;
  }
  if (text.includes('aircondition') || text.includes('air_condition') || text.includes('空调') ||
    text.includes('heater') || text.includes('暖气') || text.includes('取暖') ||
    text.includes('waterheater') || text.includes('热水器')) {
    return DeviceTone.CLIMATE;
  }
  if (text.includes('humidifier') || text.includes('humid') || text.includes('加湿') ||
    text.includes('purifier') || text.includes('airfresh') || text.includes('净化') ||
    text.includes('fan') || text.includes('风扇')) {
    return DeviceTone.FRESH;
  }
  if (text.includes('camera') || text.includes('摄像') || text.includes('doorbell') ||
    text.includes('projector') || text.includes('speaker') || text.includes('音箱') ||
    text.includes('vacuum') || text.includes('robot') || text.includes('扫地') ||
    text.includes('router') || text.includes('路由')) {
    return DeviceTone.TECH;
  }
  return DeviceTone.NEUTRAL;
}

/**
 * 开启状态下的图标色。
 *
 * 彩色取在浅、深两种底色上都够亮的中间值，两种模式共用；
 * 只有中性灰在深色模式下换成一档更亮的灰，否则会沉进深色卡片里。
 */
export function toneIconColor(tone: DeviceTone, isDark: boolean): string {
  if (tone === DeviceTone.LIGHT) {
    return '#FFA726';
  }
  if (tone === DeviceTone.CLIMATE) {
    return '#3D8BFF';
  }
  if (tone === DeviceTone.FRESH) {
    return '#22B57F';
  }
  if (tone === DeviceTone.TECH) {
    return '#7C6CF0';
  }
  return isDark ? '#A5A5B2' : '#5C5C66';
}

/**
 * 开启状态下的卡片渐变，自上而下两色：顶部是该色调的淡色，底部回到卡片本身的底色。
 * 返回的数组可直接交给 MaterialCard 的 cardGradient。
 */
export function toneCardGradient(tone: DeviceTone, isDark: boolean): string[] {
  const bottom = isDark ? '#1B1B1F' : '#FFFFFF';
  let top = isDark ? '#2A2A31' : '#E7E9EE';
  if (tone === DeviceTone.LIGHT) {
    top = isDark ? '#3B2F1B' : '#FFF0D4';
  } else if (tone === DeviceTone.CLIMATE) {
    top = isDark ? '#1B2A44' : '#DBE9FF';
  } else if (tone === DeviceTone.FRESH) {
    top = isDark ? '#16332A' : '#D6F5E7';
  } else if (tone === DeviceTone.TECH) {
    top = isDark ? '#2A2545' : '#E9E6FF';
  }
  const colors: string[] = [top, bottom];
  return colors;
}
