/**
 * HitWeatherService.ets — 哈尔滨工业大学（本部）校园实时天气与「上下课双时段天气」服务。
 *
 * 特点：
 *  - 使用免费、免注册、免 API Key 的 Open-Meteo 接口（固定请求哈工大本部经纬度，绝不申请用户定位权限）；
 *  - 内存缓存 60 分钟，避免频繁请求；
 *  - 演示模式下全程纯本地合成哈尔滨冬季示例天气，严守「演示模式零外网请求」合规边界。
 */
import { rcp } from '@kit.RemoteCommunicationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HitCampusMap } from './HitCampusMap';

const DOMAIN: number = 0x0000;
const TAG: string = 'HITGradWeather';
const CACHE_TTL_MS: number = 60 * 60 * 1000;

export class HourlyWeatherPoint {
  /** ISO 格式小时键，如 "2026-12-15T18" */
  hourKey: string = '';
  tempC: number = 0;
  precipProb: number = 0;
  uvIndex: number = 0;
  weatherCode: number = 0;
}

export class CampusWeatherForecast {
  campusName: string = '哈尔滨校区';
  currentTempC: number = 0;
  currentWeatherCode: number = 0;
  currentDesc: string = '晴';
  fetchedAtMs: number = 0;
  hourly: HourlyWeatherPoint[] = [];
  isDemo: boolean = false;
}

export class ClassWeatherSummary {
  available: boolean = false;
  startHourLabel: string = '';
  startTempText: string = '';
  startDesc: string = '';
  startUvText: string = '';
  endHourLabel: string = '';
  endTempText: string = '';
  endPrecipText: string = '';
  endDesc: string = '';
  advice: string = '';
}

export class WeatherCityPreset {
  key: string;
  label: string;
  lat: number;
  lng: number;
  demoTempC: number;

  constructor(key: string, label: string, lat: number, lng: number, demoTempC: number) {
    this.key = key;
    this.label = label;
    this.lat = lat;
    this.lng = lng;
    this.demoTempC = demoTempC;
  }
}

export const WEATHER_CITY_PRESETS: WeatherCityPreset[] = [
  new WeatherCityPreset('harbin', '哈尔滨校区', HitCampusMap.MAIN_CAMPUS_LAT, HitCampusMap.MAIN_CAMPUS_LNG, -9),
  new WeatherCityPreset('zhengzhou', '郑州高研院', 34.7466, 113.6253, 4),
  new WeatherCityPreset('chongqing', '重庆研究院', 29.6223, 106.5516, 11),
  new WeatherCityPreset('suzhou', '苏州高研院', 31.2989, 120.5853, 8),
  new WeatherCityPreset('beijing', '北京研究院', 39.9042, 116.4074, 1),
  new WeatherCityPreset('shanghai', '上海基地', 31.2304, 121.4737, 9),
  new WeatherCityPreset('shenzhen', '深圳基地', 22.5431, 114.0579, 19),
  new WeatherCityPreset('weihai', '威海基地', 37.5131, 122.1204, 2)
];

export class HitWeatherService {
  private static cacheByCity: Map<string, CampusWeatherForecast> = new Map<string, CampusWeatherForecast>();
  private static lastCityKey: string = 'harbin';

  static resolveCityPreset(cityKey: string): WeatherCityPreset {
    const found: WeatherCityPreset | undefined = WEATHER_CITY_PRESETS.find(
      (c: WeatherCityPreset): boolean => c.key === cityKey
    );
    return found ?? WEATHER_CITY_PRESETS[0];
  }

  static getCached(cityKey: string = ''): CampusWeatherForecast | undefined {
    const key: string = cityKey.length > 0 ? cityKey : HitWeatherService.lastCityKey;
    return HitWeatherService.cacheByCity.get(key);
  }

  /** 将 WMO weather_code 转为简明中文天气描述。 */
  static describeWmoCode(code: number): string {
    if (code === 0) return '晴';
    if (code === 1 || code === 2) return '多云';
    if (code === 3) return '阴';
    if (code === 45 || code === 48) return '雾';
    if (code >= 51 && code <= 57) return '毛毛雨';
    if (code >= 61 && code <= 67) return '小到中雨';
    if (code >= 71 && code <= 77) return '降雪';
    if (code >= 80 && code <= 82) return '阵雨';
    if (code === 85 || code === 86) return '阵雪';
    if (code >= 95) return '雷暴';
    return '多云';
  }

  static describeUv(uv: number): string {
    if (uv < 2) return '紫外线弱';
    if (uv < 5) return '紫外线中等';
    if (uv < 7) return '紫外线强';
    return '紫外线极强';
  }

  /** 纯本地演示天气（绝不发网络请求，自动按常驻城市合成气温）。 */
  static createDemoForecast(nowMs: number = Date.now(), cityKey: string = 'harbin'): CampusWeatherForecast {
    const preset: WeatherCityPreset = HitWeatherService.resolveCityPreset(cityKey);
    const f: CampusWeatherForecast = new CampusWeatherForecast();
    f.campusName = preset.label;
    f.currentTempC = preset.demoTempC;
    f.currentWeatherCode = 0;
    f.currentDesc = '晴';
    f.fetchedAtMs = nowMs;
    f.isDemo = true;
    const baseDate: Date = new Date(nowMs);
    for (let dayOffset: number = 0; dayOffset <= 1; dayOffset++) {
      const d: Date = new Date(baseDate.getFullYear(), baseDate.getMonth(), baseDate.getDate() + dayOffset);
      const ymd: string = d.getFullYear().toString() + '-' +
        (d.getMonth() + 1).toString().padStart(2, '0') + '-' +
        d.getDate().toString().padStart(2, '0');
      for (let h: number = 0; h < 24; h++) {
        const pt: HourlyWeatherPoint = new HourlyWeatherPoint();
        pt.hourKey = ymd + 'T' + h.toString().padStart(2, '0');
        const delta: number = Math.round(Math.cos((h - 14) / 24 * Math.PI * 2) * 4);
        pt.tempC = preset.demoTempC - 1 + delta;
        pt.precipProb = h >= 20 ? 10 : 0;
        pt.uvIndex = (h >= 10 && h <= 15) ? 2.1 : 0.2;
        pt.weatherCode = h >= 20 ? 2 : 0;
        f.hourly.push(pt);
      }
    }
    return f;
  }

  /** 解析 Open-Meteo JSON 响应。 */
  static parseOpenMeteoJson(rawJson: string, nowMs: number = Date.now(),
    campusName: string = '哈尔滨校区'): CampusWeatherForecast | undefined {
    try {
      const root: Record<string, Object> = JSON.parse(rawJson) as Record<string, Object>;
      const f: CampusWeatherForecast = new CampusWeatherForecast();
      f.campusName = campusName;
      f.fetchedAtMs = nowMs;

      const cur: Record<string, Object> | undefined = root['current'] as Record<string, Object> | undefined;
      if (cur !== undefined && cur !== null) {
        f.currentTempC = Math.round(Number(cur['temperature_2m'] ?? 0));
        f.currentWeatherCode = Number(cur['weather_code'] ?? 0);
        f.currentDesc = HitWeatherService.describeWmoCode(f.currentWeatherCode);
      }

      const hourlyObj: Record<string, Object> | undefined = root['hourly'] as Record<string, Object> | undefined;
      if (hourlyObj !== undefined && hourlyObj !== null) {
        const times: Object[] = Array.isArray(hourlyObj['time']) ? (hourlyObj['time'] as Object[]) : [];
        const temps: Object[] = Array.isArray(hourlyObj['temperature_2m']) ? (hourlyObj['temperature_2m'] as Object[]) : [];
        const precips: Object[] = Array.isArray(hourlyObj['precipitation_probability']) ?
          (hourlyObj['precipitation_probability'] as Object[]) : [];
        const uvs: Object[] = Array.isArray(hourlyObj['uv_index']) ? (hourlyObj['uv_index'] as Object[]) : [];
        const codes: Object[] = Array.isArray(hourlyObj['weather_code']) ? (hourlyObj['weather_code'] as Object[]) : [];

        for (let i: number = 0; i < times.length; i++) {
          const tStr: string = String(times[i] ?? '');
          if (tStr.length < 13) continue;
          const pt: HourlyWeatherPoint = new HourlyWeatherPoint();
          pt.hourKey = tStr.substring(0, 13); // "YYYY-MM-DDTHH"
          pt.tempC = Math.round(Number(temps[i] ?? f.currentTempC));
          pt.precipProb = Math.round(Number(precips[i] ?? 0));
          pt.uvIndex = Number(uvs[i] ?? 0);
          pt.weatherCode = Number(codes[i] ?? f.currentWeatherCode);
          f.hourly.push(pt);
        }
      }
      return f;
    } catch (_) {
      return undefined;
    }
  }

  /** 拉取指定校区/常驻基地城市天气（零定位权限，带按城市 60 分钟缓存）。 */
  static async fetchCityWeather(cityKey: string = 'harbin', demoMode: boolean = false,
    forceRefresh: boolean = false): Promise<CampusWeatherForecast | undefined> {
    const preset: WeatherCityPreset = HitWeatherService.resolveCityPreset(cityKey);
    HitWeatherService.lastCityKey = preset.key;
    const now: number = Date.now();
    if (demoMode) {
      const demo: CampusWeatherForecast = HitWeatherService.createDemoForecast(now, preset.key);
      HitWeatherService.cacheByCity.set(preset.key, demo);
      return demo;
    }
    const existing: CampusWeatherForecast | undefined = HitWeatherService.cacheByCity.get(preset.key);
    if (!forceRefresh && existing !== undefined && !existing.isDemo &&
      (now - existing.fetchedAtMs) < CACHE_TTL_MS) {
      return existing;
    }
    const url: string = 'https://api.open-meteo.com/v1/forecast?latitude=' +
      preset.lat.toString() + '&longitude=' + preset.lng.toString() +
      '&current=temperature_2m,weather_code&hourly=temperature_2m,precipitation_probability,uv_index,weather_code' +
      '&timezone=Asia%2FShanghai&forecast_days=2';
    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 6000, transferMs: 6000 }
          }
        }
      });
      const req: rcp.Request = new rcp.Request(url, 'GET');
      const resp: rcp.Response = await session.fetch(req);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        const parsed: CampusWeatherForecast | undefined =
          HitWeatherService.parseOpenMeteoJson(resp.toString() ?? '', now, preset.label);
        if (parsed !== undefined) {
          HitWeatherService.cacheByCity.set(preset.key, parsed);
          return parsed;
        }
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'weather fetch skipped: %{public}s', String(e));
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (_) {
        }
      }
    }
    return HitWeatherService.cacheByCity.get(preset.key);
  }

  /** 拉取哈工大本部校园天气（兼容旧调用）。 */
  static async fetchHarbinCampusWeather(demoMode: boolean = false,
    forceRefresh: boolean = false): Promise<CampusWeatherForecast | undefined> {
    return HitWeatherService.fetchCityWeather('harbin', demoMode, forceRefresh);
  }

  /**
   * 为一节课提取「上课时间」与「下课时间」双时段天气与穿衣/带伞建议。
   */
  static buildClassWeather(forecast: CampusWeatherForecast | undefined, dateYmd: string,
    startHour: number, startLabel: string, endHour: number, endLabel: string): ClassWeatherSummary {
    const out: ClassWeatherSummary = new ClassWeatherSummary();
    out.startHourLabel = startLabel;
    out.endHourLabel = endLabel;
    if (forecast === undefined) {
      return out;
    }
    const findHour = (h: number): HourlyWeatherPoint | undefined => {
      const clamped: number = Math.max(0, Math.min(23, h));
      const key: string = dateYmd + 'T' + clamped.toString().padStart(2, '0');
      const exact: HourlyWeatherPoint | undefined = forecast.hourly.find((p: HourlyWeatherPoint): boolean => p.hourKey === key);
      if (exact !== undefined) return exact;
      // 若指定日期超出 2 天预报范围，降级使用今天同一小时参考温度
      const suffix: string = 'T' + clamped.toString().padStart(2, '0');
      return forecast.hourly.find((p: HourlyWeatherPoint): boolean => p.hourKey.endsWith(suffix));
    };

    const pStart: HourlyWeatherPoint | undefined = findHour(startHour);
    const pEnd: HourlyWeatherPoint | undefined = findHour(endHour);
    const sTemp: number = pStart !== undefined ? pStart.tempC : forecast.currentTempC;
    const eTemp: number = pEnd !== undefined ? pEnd.tempC : forecast.currentTempC;
    const sUv: number = pStart !== undefined ? pStart.uvIndex : 0;
    const ePrecip: number = pEnd !== undefined ? pEnd.precipProb : 0;
    const sPrecip: number = pStart !== undefined ? pStart.precipProb : 0;
    const sCode: number = pStart !== undefined ? pStart.weatherCode : forecast.currentWeatherCode;
    const eCode: number = pEnd !== undefined ? pEnd.weatherCode : forecast.currentWeatherCode;

    out.available = true;
    out.startTempText = sTemp.toString() + '°C';
    out.startDesc = HitWeatherService.describeWmoCode(sCode);
    out.startUvText = HitWeatherService.describeUv(sUv);
    out.endTempText = eTemp.toString() + '°C';
    out.endDesc = HitWeatherService.describeWmoCode(eCode);
    out.endPrecipText = '降水 ' + ePrecip.toString() + '%';

    const maxPrecip: number = Math.max(sPrecip, ePrecip);
    const minTemp: number = Math.min(sTemp, eTemp);
    if (maxPrecip >= 40) {
      out.advice = minTemp <= 0 ? '上下课时段有降雪可能，注意防滑保暖' : '降水概率 ' + maxPrecip.toString() + '%，建议带伞出行';
    } else if (eTemp <= -15) {
      out.advice = '下课气温低至 ' + eTemp.toString() + '°C，务必穿厚羽绒服与手套';
    } else if (sTemp - eTemp >= 4) {
      out.advice = '下课降温约 ' + (sTemp - eTemp).toString() + '°C，晚归注意添衣';
    } else if (minTemp <= -5) {
      out.advice = '室外偏冷，跨楼上课注意防风保暖';
    } else {
      out.advice = '天气适宜出行，祝学习科研顺利';
    }
    return out;
  }
}
