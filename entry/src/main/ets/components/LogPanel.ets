import { pasteboard } from '@kit.BasicServicesKit';
import { append_log, LOG_SOURCES, LOG_TAIL_BYTES, log_path_for, read_log_tail } from '../utils/AppLog';

// Lines kept on screen: the tail read is byte-bounded, and rendering a few
// thousand Text nodes in a Scroll costs more than the extra history is worth.
const MAX_DISPLAY_LINES: number = 400;
const REFRESH_MS: number = 1000;

@Component
export struct LogPanel {
  @Prop filesDir: string = '';
  @State private open: boolean = false;
  // Index into LOG_SOURCES: the engine's current run, its previous run, the
  // crash record, or the shell timeline. The engine log is the default because
  // it is the one the player cannot get any other way on this platform.
  @State private source: number = 0;
  @State private lines: string[] = [];
  @State private note: string = '';
  private timer: number = -1;
  private scroller: Scroller = new Scroller();

  aboutToDisappear(): void {
    this.stop();
  }

  private stop(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private refresh(): void {
    const tail = read_log_tail(log_path_for(this.filesDir, this.source), LOG_TAIL_BYTES);
    this.lines = tail.length > MAX_DISPLAY_LINES
      ? tail.slice(tail.length - MAX_DISPLAY_LINES) : tail;
    if (this.lines.length === 0) {
      if (this.source === 3) {
        this.note = '界面日志还没有内容';
      } else if (this.source === 2) {
        this.note = '没有崩溃记录，引擎还没启动过';
      } else {
        this.note = '引擎还没有写出日志，多半是没启动到日志那一步';
      }
    } else {
      this.note = '';
    }
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
    }, 0);
  }

  private setSource(index: number): void {
    this.source = index;
    this.refresh();
  }

  private show(): void {
    this.open = true;
    this.refresh();
    this.stop();
    this.timer = setInterval(() => {
      this.refresh();
    }, REFRESH_MS);
  }

  private hide(): void {
    this.open = false;
    this.stop();
  }

  private async copy_all(): Promise<void> {
    const text = this.lines.join('\n');
    if (text.length === 0) {
      return;
    }
    append_log(this.filesDir, 'log', 'copied ' + this.lines.length.toString() + ' lines');
    try {
      const data = pasteboard.createData('text/plain', text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({ message: '日志已复制' });
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: '复制失败' });
    }
  }

  private line_color(line: string): string {
    const lower = line.toLowerCase();
    if (lower.includes('fail') || lower.includes('error') || lower.includes('missing')
      || lower.includes('denied') || lower.includes('crash') || lower.startsWith('sig')) {
      return '#E57373';
    }
    if (line.includes('[shell]') || line.includes('[entry]') || line.includes('[startup]')) {
      return '#D8B24A';
    }
    return '#C8C8C8';
  }

  @Builder
  private PanelButton(label: string, action: () => void) {
    Button(label)
      .type(ButtonType.Normal)
      .fontSize(13)
      .height(32)
      .backgroundColor('#2C2C2C')
      .fontColor('#E8E8E8')
      .margin({ left: 8 })
      .onClick(() => {
        action();
      })
  }

  @Builder
  private SourceChip(label: string, index: number) {
    Button(label)
      .type(ButtonType.Normal)
      .fontSize(12)
      .fontWeight(this.source === index ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.source === index ? '#D8B24A' : '#8A8A8A')
      .height(28)
      .padding({ left: 12, right: 12 })
      .backgroundColor(this.source === index ? '#332B1E' : '#242424')
      .borderRadius(8)
      .margin({ right: 8 })
      .onClick(() => {
        this.setSource(index);
      })
  }

  @Builder
  private Panel() {
    Column() {
      Row() {
        Text('运行日志')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#D8B24A')
        Blank()
        this.PanelButton('刷新', (): void => {
          this.refresh();
        })
        this.PanelButton('复制', (): void => {
          this.copy_all();
        })
        this.PanelButton('关闭', (): void => {
          this.hide();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12 })

      Row() {
        ForEach(LOG_SOURCES, (label: string, index: number) => {
          this.SourceChip(label, index)
        }, (label: string, index: number) => index.toString() + '|' + label)
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 10 })

      if (this.note.length > 0) {
        Text(this.note)
          .fontSize(13)
          .fontColor('#909090')
          .width('100%')
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
      } else {
        Scroll(this.scroller) {
          Column() {
            ForEach(this.lines, (line: string, index: number) => {
              Text(line)
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor(this.line_color(line))
                .width('100%')
            }, (line: string, index: number) => index.toString() + '|' + line)
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 12 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
        .align(Alignment.TopStart)
      }
    }
    .width('72%')
    .height('56%')
    .constraintSize({ minWidth: 300, maxWidth: 760, minHeight: 220 })
    .backgroundColor('#EE1C1C1C')
    .borderRadius(12)
    .border({ width: 1, color: '#3A3A3A' })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    if (this.open) {
      this.Panel()
    } else {
      Button('日志')
        .type(ButtonType.Normal)
        .fontSize(13)
        .height(40)
        .padding({ left: 16, right: 16 })
        .backgroundColor('#CC202020')
        .fontColor('#D8B24A')
        .borderRadius(10)
        .onClick(() => {
          this.show();
        })
    }
  }
}
