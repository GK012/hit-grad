/**
 * HitCampusMap.ets — 哈尔滨工业大学（本部：一校区 / 二校区 / 科学园）教学楼与校园地标静态坐标库。
 *
 * 设计原则：
 *  - 零第三方地图 SDK，零定位权限申请；
 *  - 根据课表教室字段（如「正心212」「诚意208」「二区主楼B302」「科学园2H」）自动模糊匹配建筑坐标；
 *  - 一键拉起系统地图（花瓣地图 / 高德 / 通用 geo URI）或内置网页高德定位页。
 */
import { common, Want } from '@kit.AbilityKit';

export class HitBuildingInfo {
  id: string = '';
  name: string = '';
  campus: string = '';
  category: string = '';
  /** GCJ-02 纬度（适配国内花瓣地图 / 高德地图） */
  latitude: number = 0;
  /** GCJ-02 经度 */
  longitude: number = 0;
  aliases: string[] = [];

  constructor(id: string, name: string, campus: string, category: string,
    lat: number, lng: number, aliases: string[]) {
    this.id = id;
    this.name = name;
    this.campus = campus;
    this.category = category;
    this.latitude = lat;
    this.longitude = lng;
    this.aliases = aliases;
  }
}

export class HitCampusMap {
  /** 哈工大一校区中心坐标（用于天气与默认定位） */
  static readonly MAIN_CAMPUS_LAT: number = 45.7429;
  static readonly MAIN_CAMPUS_LNG: number = 126.6326;

  static readonly BUILDINGS: HitBuildingInfo[] = [
    new HitBuildingInfo('zhengxin', '正心楼', '哈工大一校区', '公共教学楼', 45.7438, 126.6309,
      ['正心', '正心楼', 'zx']),
    new HitBuildingInfo('chengyi', '诚意楼', '哈工大一校区', '公共教学楼', 45.7430, 126.6345,
      ['诚意', '诚意楼', 'cy']),
    new HitBuildingInfo('zhizhi', '致知楼', '哈工大一校区', '公共教学楼', 45.7445, 126.6331,
      ['致知', '致知楼', 'zz']),
    new HitBuildingInfo('gewu', '格物楼', '哈工大一校区', '教学科研楼', 45.7453, 126.6305,
      ['格物', '格物楼', 'gw']),
    new HitBuildingInfo('mingde', '明德楼', '哈工大一校区', '教学科研楼', 45.7448, 126.6285,
      ['明德', '明德楼']),
    new HitBuildingInfo('lixue', '理学楼', '哈工大一校区', '理学教学楼', 45.7440, 126.6272,
      ['理学', '理学楼']),
    new HitBuildingInfo('dianji', '电机楼', '哈工大一校区', '电气/机电楼', 45.7460, 126.6328,
      ['电机', '电机楼']),
    new HitBuildingInfo('zhulou', '一校区主楼', '哈工大一校区', '标志教学楼', 45.7465, 126.6342,
      ['一区主楼', '一校区主楼', '主楼']),
    new HitBuildingInfo('xinjishu', '新技术楼', '哈工大一校区', '计算机/控制楼', 45.7421, 126.6318,
      ['新技术', '新技术楼']),
    new HitBuildingInfo('zhizao', '制造楼', '哈工大一校区', '机电科研楼', 45.7471, 126.6312,
      ['制造楼', '制造']),
    new HitBuildingInfo('jixie', '机械楼', '哈工大一校区', '机电教学楼', 45.7468, 126.6355,
      ['机械楼', '机械']),
    new HitBuildingInfo('cailiao', '材料楼', '哈工大一校区', '材料科研楼', 45.7456, 126.6362,
      ['材料楼', '材料']),
    new HitBuildingInfo('huodong', '学生活动中心', '哈工大一校区', '活动与报告厅', 45.7407, 126.6306,
      ['活动中心', '学生活动中心']),
    new HitBuildingInfo('tiyuguan', '一校区体育馆', '哈工大一校区', '体育场馆', 45.7405, 126.6348,
      ['体育馆', '风雨操场', '体操房', '健身房', '游泳馆']),
    new HitBuildingInfo('lib1', '一校区图书馆', '哈工大一校区', '图书馆', 45.7426, 126.6327,
      ['图书馆', '一区图书馆', '一校区图书馆']),
    new HitBuildingInfo('dongli', '动力楼', '哈工大一校区', '能源科研楼', 45.7474, 126.6335,
      ['动力楼', '动力']),
    new HitBuildingInfo('kexueyuan', '科学园', '哈工大科学园', '科研园区', 45.7368, 126.6362,
      ['科学园', '2H', '2E', '2F', '2G', '2A', '2B', '2C', '2D', '科创大厦', '航天馆']),
    new HitBuildingInfo('erqu_zhulou', '二校区主楼', '哈工大二校区', '公共教学楼', 45.7524, 126.6801,
      ['二区主楼', '二校区主楼', '二区B', '二区A']),
    new HitBuildingInfo('erqu_jiaotong', '二校区交通楼', '哈工大二校区', '交通学院楼', 45.7535, 126.6822,
      ['交通楼', '交通学院']),
    new HitBuildingInfo('erqu_tumu', '二校区土木楼', '哈工大二校区', '土木学院楼', 45.7512, 126.6815,
      ['土木楼', '土木科研楼', '土木']),
    new HitBuildingInfo('erqu_shizheng', '二校区市政环境楼', '哈工大二校区', '环境学院楼', 45.7506, 126.6788,
      ['市政楼', '环境楼', '市政环境']),
    new HitBuildingInfo('erqu_lib', '二校区图书馆', '哈工大二校区', '图书馆', 45.7518, 126.6795,
      ['二区图书馆', '二校区图书馆']),
    new HitBuildingInfo('tumu_jianzhu', '建筑与设计学院馆', '哈工大建筑馆', '建筑学院', 45.7559, 126.6384,
      ['建筑馆', '土木楼西大直街', '建筑学院']),
    new HitBuildingInfo('guoji', '留学生教学楼', '哈工大一校区', '教学楼', 45.7442, 126.6338,
      ['留学生', '国际教育'])
  ];

  /**
   * 根据教室文本（如 "正心212"、"诚意208"、"二区主楼B301"、"科学园2H栋"）匹配哈工大建筑。
   */
  static matchBuilding(classroom: string): HitBuildingInfo | undefined {
    const raw: string = classroom.trim();
    if (raw.length === 0) {
      return undefined;
    }
    const lower: string = raw.toLowerCase();
    // 优先匹配更长、更具体的别名（避免「二区主楼」被「主楼」抢先匹配）
    let best: HitBuildingInfo | undefined = undefined;
    let bestLen: number = 0;
    for (let i: number = 0; i < HitCampusMap.BUILDINGS.length; i++) {
      const b: HitBuildingInfo = HitCampusMap.BUILDINGS[i];
      for (let j: number = 0; j < b.aliases.length; j++) {
        const alias: string = b.aliases[j].toLowerCase();
        if (lower.includes(alias) && alias.length > bestLen) {
          best = b;
          bestLen = alias.length;
        }
      }
    }
    return best;
  }

  /** 构建高德网页定位 URL（当设备未安装系统地图或 PC 端查看时作为可靠兜底）。 */
  static buildAmapWebUrl(building: HitBuildingInfo, roomText: string = ''): string {
    const label: string = roomText.trim().length > 0 ?
      building.name + ' (' + roomText.trim() + ')' : building.name;
    return 'https://uri.amap.com/marker?position=' +
      building.longitude.toFixed(6) + ',' + building.latitude.toFixed(6) +
      '&name=' + encodeURIComponent(label) + '&coordinate=gaode&callnative=1';
  }

  /**
   * 尝试唤起系统地图导航（花瓣地图 / 系统地图 geo URI）；失败返回 false 由页面降级打开网页地图。
   */
  static async openNativeNavigation(context: common.UIAbilityContext, building: HitBuildingInfo,
    roomText: string = ''): Promise<boolean> {
    const label: string = roomText.trim().length > 0 ? building.name + ' ' + roomText.trim() : building.name;
    const petalWant: Want = {
      action: 'ohos.want.action.viewData',
      uri: 'maps://navigation?daddr=' + building.latitude.toFixed(6) + ',' + building.longitude.toFixed(6) +
        '&dname=' + encodeURIComponent(label) + '&type=walk'
    };
    try {
      await context.startAbility(petalWant);
      return true;
    } catch (_) {
    }
    const geoWant: Want = {
      action: 'ohos.want.action.viewData',
      uri: 'geo:' + building.latitude.toFixed(6) + ',' + building.longitude.toFixed(6) +
        '?q=' + encodeURIComponent(label)
    };
    try {
      await context.startAbility(geoWant);
      return true;
    } catch (_) {
      return false;
    }
  }
}
