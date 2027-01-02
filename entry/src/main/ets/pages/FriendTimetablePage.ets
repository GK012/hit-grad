/**
 * FriendTimetablePage.ets — 好友课表与课题组共同空闲查询（100% 兼容 HITA1 口令协议）。
 *
 * 适合研究生约组会、约同门讨论、找共同自习时段：
 *  - 一键生成 HITA1 课表口令（默认仅分享忙闲，可选包含课程与教室）；
 *  - 导入好友/同门分享的 HITA1 口令（本机只读保存，支持备注与移除）；
 *  - 多人按周对比共同空闲，支持颜色+文字双编码（满足色觉无障碍），一键跳本部场地课表查空教室。
 */
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { generateId, GradAppearanceConfig, GradCourse, GradSession, GradTimetable } from '../common/model/GradModels';
import { GradStorage } from '../common/store/GradStorage';
import { GradTheme, NAV_BAR_KEY, STATUS_BAR_KEY, SYSTEM_DARK_KEY } from '../common/theme/GradTheme';
import { GradHaptics } from '../common/util/GradHaptics';
import { WEEKDAY_SHORT } from '../common/util/GradTimeUtils';
import { GradEasUrls } from '../feature/eas/GradEasConfig';
import { GradFriendCodec } from '../feature/friends/GradFriendCodec';
import {
  FriendSlot,
  GradFriendProtocol,
  SavedFriendEntry,
  SharedTimetable
} from '../feature/friends/GradFriendProtocol';

@Entry
@Component
struct FriendTimetablePage {
  @StorageProp(STATUS_BAR_KEY) statusBarInset: number = 38;
  @StorageProp(NAV_BAR_KEY) navBarInset: number = 24;
  @StorageProp(SYSTEM_DARK_KEY) systemIsDark: boolean = false;

  @State appearance: GradAppearanceConfig = new GradAppearanceConfig();
  @State activeTimetable: GradTimetable | undefined = undefined;
  @State ownTable: SharedTimetable | undefined = undefined;
  @State friends: SavedFriendEntry[] = [];
  @State checkedIds: string[] = [];
  @State week: number = 1;
  @State totalWeeks: number = 18;
  @State slots: FriendSlot[] = [];
  @State freeSlotCount: number = 0;
  @State selectedSlot: FriendSlot | undefined = undefined;
  @State selectedConsecutive: FriendSlot[] = [];

  // 分享我的课表 Sheet
  @State showShareSheet: boolean = false;
  @State shareNickname: string = '研究生';
  @State shareFull: boolean = false;
  @State generatedToken: string = '';
  @State busyShare: boolean = false;

  // 导入好友课表 Sheet
  @State showImportSheet: boolean = false;
  @State importText: string = '';
  @State importAlias: string = '';
  @State busyImport: boolean = false;

  async aboutToAppear(): Promise<void> {
    const ctx: common.Context = this.getUIContext().getHostContext() as common.Context;
    await GradStorage.getInstance().init(ctx);
    await this.loadAll();
  }

  private isDarkTheme(): boolean {
    return GradTheme.resolveIsDark(this.appearance.themeMode, this.systemIsDark);
  }

  private async loadAll(): Promise<void> {
    const store: GradStorage = GradStorage.getInstance();
    this.appearance = await store.loadAppearance();
    const session: GradSession | undefined = await store.loadSession();
    this.shareNickname = this.appearance.nickname.trim() || session?.studentName?.trim() || '我';
    this.activeTimetable = await store.loadActiveTimetable();
    this.friends = await store.loadFriendEntries();
    this.checkedIds = this.friends.map((f: SavedFriendEntry): string => f.shareId);

    if (this.activeTimetable !== undefined && this.activeTimetable.courses.length > 0) {
      try {
        this.ownTable = GradFriendProtocol.fromGradTimetable(this.activeTimetable, '我', true);
        this.totalWeeks = GradFriendProtocol.weekCount(this.ownTable);
        this.week = GradFriendProtocol.weekOf(this.ownTable, Date.now());
      } catch (_) {
        this.ownTable = undefined;
      }
    } else {
      this.ownTable = undefined;
    }
    this.recomputeGrid();
  }

  private recomputeGrid(): void {
    this.selectedSlot = undefined;
    this.selectedConsecutive = [];
    if (this.ownTable === undefined) {
      this.slots = [];
      this.freeSlotCount = 0;
      return;
    }
    const activeFriends: SharedTimetable[] = this.friends
      .filter((f: SavedFriendEntry): boolean => this.checkedIds.indexOf(f.shareId) >= 0)
      .map((f: SavedFriendEntry): SharedTimetable => f.table);
    this.slots = GradFriendProtocol.compareWeek(this.ownTable, activeFriends, this.week);
    this.freeSlotCount = this.slots.filter((s: FriendSlot): boolean => s.free).length;
  }

  private toggleFriend(shareId: string): void {
    GradHaptics.tick();
    if (this.checkedIds.indexOf(shareId) >= 0) {
      this.checkedIds = this.checkedIds.filter((id: string): boolean => id !== shareId);
    } else {
      this.checkedIds = this.checkedIds.concat(shareId);
    }
    this.recomputeGrid();
  }

  private slotAt(day: number, period: number): FriendSlot | undefined {
    const periodsCount: number = this.ownTable?.periods.length ?? 12;
    const idx: number = (day - 1) * periodsCount + (period - 1);
    return idx >= 0 && idx < this.slots.length ? this.slots[idx] : undefined;
  }

  private selectSlot(slot: FriendSlot): void {
    GradHaptics.tick();
    this.selectedSlot = slot;
    this.selectedConsecutive = slot.free ? GradFriendProtocol.consecutiveFree(this.slots, slot.from) : [];
  }

  private async generateShareToken(): Promise<void> {
    if (this.busyShare || this.activeTimetable === undefined) {
      return;
    }
    this.busyShare = true;
    try {
      const snap: SharedTimetable = GradFriendProtocol.fromGradTimetable(
        this.activeTimetable, this.shareNickname, this.shareFull
      );
      this.generatedToken = await GradFriendCodec.encode(snap);
      this.copyText(this.generatedToken, '已生成并复制 HITA1 课表口令');
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({
        message: e instanceof Error ? e.message : '生成课表口令失败'
      });
    } finally {
      this.busyShare = false;
    }
  }

  private copyText(text: string, toast: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.getUIContext().getPromptAction().showToast({ message: toast });
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '复制失败，请手动长按复制' });
    }
  }

  private pasteFriendToken(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.getSystemPasteboard().getDataSync();
      const txt: string = data.getPrimaryText() ?? '';
      if (txt.trim().length > 0) {
        this.importText = txt.trim();
        this.getUIContext().getPromptAction().showToast({ message: '已粘贴剪贴板中的课表口令' });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: '剪贴板为空' });
      }
    } catch (_) {
      this.getUIContext().getPromptAction().showToast({ message: '请手动粘贴到输入框' });
    }
  }

  private async confirmImportFriend(): Promise<void> {
    if (this.busyImport) {
      return;
    }
    const raw: string = this.importText.trim();
    if (raw.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请先粘贴好友的 HITA1 课表口令' });
      return;
    }
    this.busyImport = true;
    try {
      const token: string = GradFriendProtocol.extractToken(raw);
      const table: SharedTimetable = await GradFriendCodec.decode(token);
      const alias: string = this.importAlias.trim() || table.nickname;
      table.nickname = alias;

      const entry: SavedFriendEntry = new SavedFriendEntry();
      entry.token = token;
      entry.shareId = table.shareId;
      entry.nickname = alias;
      entry.importedAt = Date.now();
      entry.table = table;

      const next: SavedFriendEntry[] = this.friends.filter((f: SavedFriendEntry): boolean => f.shareId !== entry.shareId);
      next.unshift(entry);
      await GradStorage.getInstance().saveFriendEntries(next);
      this.friends = next;
      if (this.checkedIds.indexOf(entry.shareId) < 0) {
        this.checkedIds = [entry.shareId].concat(this.checkedIds);
      }
      this.showImportSheet = false;
      this.importText = '';
      this.importAlias = '';
      this.recomputeGrid();
      this.getUIContext().getPromptAction().showToast({ message: '已添加好友课表：' + alias });
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({
        message: e instanceof Error ? e.message : '导入失败，请核对 HITA1 课表口令'
      });
    } finally {
      this.busyImport = false;
    }
  }

  private async scheduleJointStudy(slot: FriendSlot): Promise<void> {
    if (this.activeTimetable === undefined) return;
    const span: FriendSlot[] = this.selectedConsecutive.length > 0 ? this.selectedConsecutive : [slot];
    const first: FriendSlot = span[0];
    const last: FriendSlot = span[span.length - 1];
    const names: string[] = this.friends
      .filter((f: SavedFriendEntry): boolean => this.checkedIds.indexOf(f.shareId) >= 0)
      .map((f: SavedFriendEntry): string => f.nickname);
    const title: string = names.length > 0 ? ('共同自习 / 讨论（' + names.slice(0, 2).join('、') + '）') : '共同自习 / 讨论';
    const course: GradCourse = new GradCourse();
    course.id = generateId('study');
    course.name = title;
    course.classroom = '待定教室';
    course.teacher = names.join('、');
    course.dayOfWeek = first.day;
    course.beginSection = first.period;
    course.sectionCount = Math.max(1, Math.min(12 - first.period + 1, last.period - first.period + 1));
    course.weeks = [this.week];
    course.manual = true;
    this.activeTimetable.courses.push(course);
    this.activeTimetable.updatedAt = Date.now();
    await GradStorage.getInstance().upsertTimetable(this.activeTimetable, true, '添加共同自习前备份', false);
    const invite: string = '【约自习/讨论邀请】第' + this.week.toString() + '周 周' + WEEKDAY_SHORT[first.day - 1] +
      ' 第' + first.period.toString() + '-' + last.period.toString() + '节（' +
      GradFriendProtocol.formatClock(first.from) + '–' + GradFriendProtocol.formatClock(last.to) +
      '）' + (names.length > 0 ? '，参与：' + names.join('、') : '');
    this.copyText(invite, '已写入本周课表并复制邀请文案');
    GradHaptics.success();
    await this.loadAll();
  }

  private confirmRemoveFriend(entry: SavedFriendEntry): void {
    GradHaptics.warning();
    this.getUIContext().showAlertDialog({
      title: '移除好友课表',
      message: '确定从本机移除「' + entry.nickname + '」的课表吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '移除',
        fontColor: GradTheme.DANGER,
        action: async () => {
          const next: SavedFriendEntry[] = this.friends.filter((f: SavedFriendEntry): boolean => f.shareId !== entry.shareId);
          await GradStorage.getInstance().saveFriendEntries(next);
          this.friends = next;
          this.checkedIds = this.checkedIds.filter((id: string): boolean => id !== entry.shareId);
          this.recomputeGrid();
          this.getUIContext().getPromptAction().showToast({ message: '已移除：' + entry.nickname });
        }
      }
    });
  }

  build() {
    Column() {
      // 顶栏
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([GradTheme.TEXT]);
        }
        .width(40)
        .height(40)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('返回')
        .onClick(() => {
          this.getUIContext().getRouter().back();
        });

        Column({ space: 1 }) {
          Text('好友课表与共同空闲')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(GradTheme.TEXT);
          Text('兼容 HITA1 口令 · 本机只读对比')
            .fontSize(11)
            .fontColor(GradTheme.TEXT_MUTED);
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1);

        Button('分享')
          .height(36)
          .padding({ left: 12, right: 12 })
          .fontSize(13)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(18)
          .onClick(() => {
            this.generatedToken = '';
            this.showShareSheet = true;
          });

        Button('导入')
          .height(36)
          .padding({ left: 12, right: 12 })
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(18)
          .onClick(() => {
            this.showImportSheet = true;
          });
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.statusBarInset + 8, bottom: 10 })
      .backgroundColor(GradTheme.SURFACE)
      .border({ width: { bottom: 0.5 }, color: GradTheme.DIVIDER });

      Scroll() {
        Column({ space: 12 }) {
          // 1. 参与对比的同门/好友列表
          Column({ space: 10 }) {
            Row() {
              Text('对比成员（我 + ' + this.checkedIds.length.toString() + ' 位好友）')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(GradTheme.TEXT)
                .layoutWeight(1);
              if (this.ownTable !== undefined) {
                Text('本周共同空闲 ' + this.freeSlotCount.toString() + ' 节')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(GradTheme.SUCCESS);
              }
            }
            .width('100%');

            if (this.friends.length === 0) {
              Text('还没有导入好友课表。点击右上角「导入」粘贴同门/室友发来的课表口令，或点「分享」生成你的忙闲口令（兼容 HITA NEXT）。')
                .fontSize(12.5)
                .lineHeight(18)
                .fontColor(GradTheme.TEXT_SECONDARY);
            } else {
              Flex({ wrap: FlexWrap.Wrap, space: { main: { value: 8, unit: 1 }, cross: { value: 8, unit: 1 } } }) {
                ForEach(this.friends, (entry: SavedFriendEntry) => {
                  Row({ space: 6 }) {
                    Text(entry.nickname)
                      .fontSize(13)
                      .fontWeight(this.checkedIds.indexOf(entry.shareId) >= 0 ? FontWeight.Bold : FontWeight.Regular)
                      .fontColor(this.checkedIds.indexOf(entry.shareId) >= 0 ? Color.White : GradTheme.TEXT)
                      .padding({ left: 12, right: 4, top: 7, bottom: 7 })
                      .onClick(() => {
                        this.toggleFriend(entry.shareId);
                      });
                    Stack() {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(11)
                        .fontColor([this.checkedIds.indexOf(entry.shareId) >= 0 ? '#E6FFFFFF' : GradTheme.TEXT_MUTED]);
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .accessibilityText('移除' + entry.nickname)
                    .onClick(() => {
                      this.confirmRemoveFriend(entry);
                    });
                  }
                  .height(36)
                  .padding({ right: 4 })
                  .borderRadius(18)
                  .backgroundColor(this.checkedIds.indexOf(entry.shareId) >= 0 ?
                    GradTheme.PRIMARY_FILL : GradTheme.SURFACE_ALT);
                }, (entry: SavedFriendEntry) => entry.shareId + '_' + entry.nickname);
              }
              .width('100%');
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor(GradTheme.SURFACE)
          .borderRadius(18)
          .border({ width: 0.6, color: GradTheme.DIVIDER })
          .alignItems(HorizontalAlign.Start);

          // 2. 周次切换 + 共同空闲网格
          if (this.ownTable === undefined) {
            Column({ space: 8 }) {
              Text('请先导入或添加自己的研究生课表，即可开始对比共同空闲时间。')
                .fontSize(13.5)
                .fontColor(GradTheme.TEXT_SECONDARY)
                .textAlign(TextAlign.Center);
            }
            .width('100%')
            .padding(24)
            .backgroundColor(GradTheme.SURFACE)
            .borderRadius(18)
            .alignItems(HorizontalAlign.Center);
          } else {
            Column({ space: 10 }) {
              Row() {
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.chevron_left'))
                    .fontSize(16)
                    .fontColor([GradTheme.TEXT]);
                }
                .width(36)
                .height(36)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .enabled(this.week > 1)
                .accessibilityText('上一周')
                .onClick(() => {
                  if (this.week > 1) {
                    GradHaptics.tick();
                    this.week--;
                    this.recomputeGrid();
                  }
                });

                Text('第 ' + this.week.toString() + ' 周')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(GradTheme.TEXT)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center);

                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(16)
                    .fontColor([GradTheme.TEXT]);
                }
                .width(36)
                .height(36)
                .backgroundColor(GradTheme.SURFACE_ALT)
                .enabled(this.week < this.totalWeeks)
                .accessibilityText('下一周')
                .onClick(() => {
                  if (this.week < this.totalWeeks) {
                    GradHaptics.tick();
                    this.week++;
                    this.recomputeGrid();
                  }
                });
              }
              .width('100%');

              // 图例（颜色 + 文字双编码）
              Row({ space: 12 }) {
                this.legendDot('空', '全员空闲', GradTheme.SUCCESS_BG, GradTheme.SUCCESS);
                this.legendDot('忙', '有人有课', GradTheme.SURFACE_ALT, GradTheme.TEXT_SECONDARY);
                this.legendDot('?', '超出日期', GradTheme.WARNING_BG, GradTheme.WARNING);
              }
              .width('100%');

              // 表头
              Row({ space: 3 }) {
                Text('节')
                  .fontSize(11)
                  .fontColor(GradTheme.TEXT_MUTED)
                  .width(24)
                  .textAlign(TextAlign.Center);
                ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
                  Text(WEEKDAY_SHORT[day - 1])
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(GradTheme.TEXT_SECONDARY)
                    .layoutWeight(1)
                    .textAlign(TextAlign.Center);
                }, (day: number) => 'fh_' + day.toString());
              }
              .width('100%');

              // 12 节 × 7 天对比网格
              ForEach([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], (period: number) => {
                Row({ space: 3 }) {
                  Text(period.toString())
                    .fontSize(11)
                    .fontColor(GradTheme.TEXT_MUTED)
                    .width(24)
                    .textAlign(TextAlign.Center);
                  ForEach([1, 2, 3, 4, 5, 6, 7], (day: number) => {
                    this.gridCell(day, period);
                  }, (day: number) => 'fc_' + day.toString() + '_' + period.toString());
                }
                .width('100%');
              }, (period: number) => 'fp_' + period.toString());
            }
            .width('100%')
            .padding(14)
            .backgroundColor(GradTheme.SURFACE)
            .borderRadius(18)
            .border({ width: 0.6, color: GradTheme.DIVIDER });
          }

          // 3. 选中格子详情卡
          if (this.selectedSlot !== undefined) {
            this.slotDetailCard(this.selectedSlot as FriendSlot);
          }

          Blank().height(this.navBarInset + 20);
        }
        .padding(16);
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Off);

      // 分享 Sheet
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showShareSheet, this.shareSheetContent(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          systemMaterial: GradTheme.safeImmersiveMaterial(
            true, true, this.isDarkTheme(), this.appearance.liquidGlass
          ),
          onDisappear: () => {
            this.showShareSheet = false;
          }
        });

      // 导入 Sheet
      Column()
        .width(0)
        .height(0)
        .bindSheet(this.showImportSheet, this.importSheetContent(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          systemMaterial: GradTheme.safeImmersiveMaterial(
            true, true, this.isDarkTheme(), this.appearance.liquidGlass
          ),
          onDisappear: () => {
            this.showImportSheet = false;
          }
        });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(GradTheme.BG);
  }

  @Builder
  private legendDot(glyph: string, label: string, bg: ResourceColor, fg: ResourceColor) {
    Row({ space: 4 }) {
      Text(glyph)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(fg)
        .width(20)
        .height(20)
        .textAlign(TextAlign.Center)
        .borderRadius(6)
        .backgroundColor(bg);
      Text(label)
        .fontSize(11.5)
        .fontColor(GradTheme.TEXT_SECONDARY);
    }
  }

  @Builder
  private gridCell(day: number, period: number) {
    if (this.slotAt(day, period) !== undefined) {
      this.gridCellInner(this.slotAt(day, period) as FriendSlot);
    } else {
      Blank().layoutWeight(1).height(30);
    }
  }

  @Builder
  private gridCellInner(slot: FriendSlot) {
    Text(slot.free ? '空' : (slot.busy.length > 0 ? slot.busy.length.toString() : '?'))
      .fontSize(11)
      .fontWeight(slot.free ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(slot.free ? GradTheme.SUCCESS : (slot.busy.length > 0 ? GradTheme.TEXT_SECONDARY : GradTheme.WARNING))
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(30)
      .borderRadius(7)
      .backgroundColor(slot.free ? GradTheme.SUCCESS_BG : (slot.busy.length > 0 ? GradTheme.SURFACE_ALT : GradTheme.WARNING_BG))
      .border(this.selectedSlot?.from === slot.from ? { width: 1.5, color: GradTheme.PRIMARY } : { width: 0 })
      .accessibilityText(WEEKDAY_SHORT[slot.day - 1] + '第' + slot.period.toString() + '节' +
        (slot.free ? '全员空闲' : (slot.busy.length > 0 ? slot.busy.length.toString() + '人有课' : '超出日期')))
      .onClick(() => {
        this.selectSlot(slot);
      });
  }

  @Builder
  private slotDetailCard(slot: FriendSlot) {
    Column({ space: 8 }) {
      Row() {
        Text('第 ' + this.week.toString() + ' 周 · 周' + WEEKDAY_SHORT[slot.day - 1] + ' 第 ' + slot.period.toString() + ' 节')
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Text(GradFriendProtocol.formatClock(slot.from) + '–' + GradFriendProtocol.formatClock(slot.to))
          .fontSize(12)
          .fontColor(GradTheme.TEXT_SECONDARY);
      }
      .width('100%');

      if (slot.free) {
        Text(this.selectedConsecutive.length > 1 ?
          '全员共同空闲（可连排第 ' + this.selectedConsecutive[0].period.toString() + '–' +
            this.selectedConsecutive[this.selectedConsecutive.length - 1].period.toString() + ' 节，' +
            GradFriendProtocol.formatClock(this.selectedConsecutive[0].from) + '–' +
            GradFriendProtocol.formatClock(this.selectedConsecutive[this.selectedConsecutive.length - 1].to) + '）' :
          '全员共同空闲，适合约组会、讨论或共同自习')
          .fontSize(13)
          .fontColor(GradTheme.SUCCESS);

        Row({ space: 8 }) {
          Button('发起自习并入课表')
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(GradTheme.PRIMARY_FILL)
            .borderRadius(12)
            .onClick(() => {
              void this.scheduleJointStudy(slot);
            });
          Button('查空教室')
            .height(40)
            .padding({ left: 14, right: 14 })
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.PRIMARY)
            .backgroundColor(GradTheme.PRIMARY_SOFT)
            .borderRadius(12)
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({
                url: 'pages/WebBrowserPage',
                params: { title: '本部场地课表', url: GradEasUrls.GCOURSE_CLASSROOM_PAGE }
              });
            });
        }
        .width('100%');
      } else {
        if (slot.busy.length > 0) {
          Text('有课成员：' + slot.busy.join('、'))
            .fontSize(13)
            .fontColor(GradTheme.TEXT);
        }
        if (slot.details.length > 0) {
          ForEach(slot.details, (line: string) => {
            Text(line)
              .fontSize(12)
              .fontColor(GradTheme.TEXT_SECONDARY);
          }, (line: string) => line);
        }
        if (slot.unknown.length > 0) {
          Text('超出课表日期范围：' + slot.unknown.join('、'))
            .fontSize(12)
            .fontColor(GradTheme.WARNING);
        }
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(GradTheme.SURFACE)
    .borderRadius(18)
    .border({ width: 0.6, color: GradTheme.DIVIDER })
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private shareSheetContent() {
    Column({ space: 12 }) {
      Row() {
        Text('分享我的课表（HITA1 口令）')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([GradTheme.TEXT_SECONDARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('关闭')
        .onClick(() => {
          this.showShareSheet = false;
        });
      }
      .width('100%');

      Text('生成的口令与 HITA NEXT、HITA Android 及 HITA Aura 完全互通。默认仅分享忙闲状态，保护课程隐私。')
        .fontSize(12.5)
        .fontColor(GradTheme.TEXT_SECONDARY);

      TextInput({ placeholder: '展示给好友的昵称', text: this.shareNickname })
        .height(42)
        .fontSize(14)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(12)
        .onChange((v: string) => {
          this.shareNickname = v;
        });

      Row() {
        Column({ space: 2 }) {
          Text('包含课程名称与教室')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(GradTheme.TEXT);
          Text('关闭时仅分享有课/空闲时段')
            .fontSize(11.5)
            .fontColor(GradTheme.TEXT_SECONDARY);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);

        Toggle({ type: ToggleType.Switch, isOn: this.shareFull })
          .selectedColor(GradTheme.PRIMARY)
          .onChange((v: boolean) => {
            this.shareFull = v;
            this.generatedToken = '';
          });
      }
      .width('100%');

      if (this.generatedToken.length > 0) {
        Text(this.generatedToken)
          .fontSize(11.5)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding(10)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(10);
      }

      Button(this.busyShare ? '正在生成口令…' : (this.generatedToken.length > 0 ? '重新复制口令' : '生成并复制 HITA1 口令'))
        .width('100%')
        .height(44)
        .fontSize(14.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(GradTheme.PRIMARY_FILL)
        .borderRadius(12)
        .enabled(!this.busyShare && this.activeTimetable !== undefined)
        .onClick(() => {
          if (this.generatedToken.length > 0) {
            this.copyText(this.generatedToken, '已复制 HITA1 课表口令');
          } else {
            void this.generateShareToken();
          }
        });
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
    .alignItems(HorizontalAlign.Start);
  }

  @Builder
  private importSheetContent() {
    Column({ space: 12 }) {
      Row() {
        Text('导入好友课表')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(GradTheme.TEXT)
          .layoutWeight(1);
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([GradTheme.TEXT_SECONDARY]);
        }
        .width(34)
        .height(34)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .accessibilityText('关闭')
        .onClick(() => {
          this.showImportSheet = false;
        });
      }
      .width('100%');

      Text('粘贴好友发来的 HITA1: 课表口令，系统仅保存在你的设备本地用于共同空闲对比。')
        .fontSize(12.5)
        .fontColor(GradTheme.TEXT_SECONDARY);

      TextArea({ placeholder: '在此粘贴包含 HITA1: 的消息或口令', text: this.importText })
        .height(110)
        .fontSize(12.5)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(12)
        .onChange((v: string) => {
          this.importText = v;
        });

      TextInput({ placeholder: '备注名称（留空则使用对方昵称）', text: this.importAlias })
        .height(42)
        .fontSize(14)
        .backgroundColor(GradTheme.SURFACE_ALT)
        .borderRadius(12)
        .onChange((v: string) => {
          this.importAlias = v;
        });

      Row({ space: 8 }) {
        PasteButton({ text: PasteDescription.PASTE })
          .height(40)
          .fontSize(13)
          .fontColor(GradTheme.PRIMARY)
          .backgroundColor(GradTheme.PRIMARY_SOFT)
          .borderRadius(12)
          .onClick((event: ClickEvent, result: PasteButtonOnClickResult) => {
            if (result === PasteButtonOnClickResult.SUCCESS) {
              this.pasteFriendToken();
            } else {
              this.getUIContext().getPromptAction().showToast({ message: '请长按输入框手动粘贴' });
            }
          });
        Blank().layoutWeight(1);
        Button('取消')
          .height(40)
          .fontSize(13.5)
          .fontColor(GradTheme.TEXT_SECONDARY)
          .backgroundColor(GradTheme.SURFACE_ALT)
          .borderRadius(12)
          .onClick(() => {
            this.showImportSheet = false;
          });
        Button(this.busyImport ? '解析中…' : '确认导入')
          .height(40)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor(GradTheme.PRIMARY_FILL)
          .borderRadius(12)
          .enabled(!this.busyImport)
          .onClick(() => {
            void this.confirmImportFriend();
          });
      }
      .width('100%');
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
    .alignItems(HorizontalAlign.Start);
  }
}
