/**
 * WidgetCard.ets — 工大研助手鸿蒙桌面万能卡片（自动适配 2×2 紧凑卡 与 2×4 今日日程/DDL/校园卡总览卡）。
 */
let widgetStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct WidgetCard {
  @LocalStorageProp('dateLabel') dateLabel: string = '工大研助手';
  @LocalStorageProp('weekLabel') weekLabel: string = '哈工大本部';
  @LocalStorageProp('headline') headline: string = '点击导入研究生课表';
  @LocalStorageProp('subline') subline: string = '今日课程 · 雨课堂 DDL · 校园卡一瞥';
  @LocalStorageProp('nextStatus') nextStatus: string = 'idle';
  @LocalStorageProp('alertText') alertText: string = '';
  @LocalStorageProp('cardBalance') cardBalance: string = '';
  @LocalStorageProp('pendingTasks') pendingTasks: number = 0;
  @LocalStorageProp('course1') course1: string = '';
  @LocalStorageProp('ddl1') ddl1: string = '';

  private openTab(tabIdx: number): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        targetTab: tabIdx
      }
    });
  }

  private statusBadgeText(): string {
    if (this.nextStatus === 'ongoing') return '上课中';
    if (this.nextStatus === 'upcoming') return '下一节';
    if (this.nextStatus === 'ddl') return '临近DDL';
    return '今日';
  }

  private statusBadgeColor(): string {
    if (this.nextStatus === 'ongoing') return '#0F766E';
    if (this.nextStatus === 'upcoming') return '#0A4DA2';
    if (this.nextStatus === 'ddl') return '#D97706';
    return '#475569';
  }

  build() {
    Column({ space: 6 }) {
      // 顶部栏：状态徽章 + 日期周次 + 校园卡余额
      Row({ space: 6 }) {
        Text(this.statusBadgeText())
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(8)
          .backgroundColor(this.statusBadgeColor());

        Text(this.dateLabel + ' · ' + this.weekLabel)
          .fontSize(11)
          .fontColor('#64748B')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1);

        if (this.cardBalance.length > 0) {
          Text('卡 ' + this.cardBalance)
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor('#0A4DA2')
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(7)
            .backgroundColor('#EBF3FF')
            .maxLines(1);
        }
      }
      .width('100%');

      // 焦点标题 + 副标题
      Text(this.headline)
        .fontSize(15.5)
        .fontWeight(FontWeight.Bold)
        .fontColor('#0F172A')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%');

      Text(this.subline)
        .fontSize(11.5)
        .fontColor('#475569')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%');

      // 封楼预警或临近 DDL / 今日课程摘要
      if (this.alertText.length > 0) {
        Text(this.alertText)
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#B91C1C')
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(8)
          .backgroundColor('#FEF2F2')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
      } else if (this.ddl1.length > 0) {
        Text('• ' + this.ddl1)
          .fontSize(11)
          .fontColor('#B45309')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
      } else if (this.course1.length > 0) {
        Text('• ' + this.course1)
          .fontSize(11)
          .fontColor('#334155')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%');
      }

      Blank();

      // 底部快捷条
      Row({ space: 8 }) {
        Text(this.pendingTasks > 0 ? ('待办 ' + this.pendingTasks.toString() + ' 项') : '点击查看详情 ›')
          .fontSize(10.5)
          .fontColor('#0A4DA2')
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
          .maxLines(1);

        Text('课表')
          .fontSize(10.5)
          .fontColor('#0A4DA2')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
          .backgroundColor('#EBF3FF')
          .onClick(() => {
            this.openTab(1);
          });
      }
      .width('100%');
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor('#FFFFFF')
    .onClick(() => {
      this.openTab(0);
    });
  }
}
