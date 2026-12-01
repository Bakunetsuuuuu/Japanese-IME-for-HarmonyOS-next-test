// 入力パッド (padability/PadAbility の窓の中身)。Android コンテナの欄に日本語を入れるため、ここで打って送る。
// 普通の入力欄なので、物理キーボードの PCモード (変換・候補ウィンドウ) がそのまま使える。
// 送る (Enter・ボタン。改行は Shift+Enter): 文章を pc/PadOutbox (クリップボード) に置いて窓を閉じる -> フォーカスが戻った欄に
// IME が入れて、パッドを出し直す (続けて打てる。Esc・やめる で閉じたときは出し直さない)。
// やめる (Esc・ボタン): 何も入れずに閉じる
import common from '@ohos.app.ability.common';
import { KeyCode } from '@kit.InputKit';
import { PadOutbox } from '../pc/PadOutbox';
import { JP_FONT_FAMILY } from '../components/JpFont';
import { PcTrace } from '../pc/PcTrace';  // [PC-TRACE]

@Entry
@Component
struct PadPage {
  @State text: string = '';

  private context(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  private send(): void {
    if (this.text.length === 0) {
      this.close();
      return;
    }
    // クリップボードに置けてから閉じる (閉じるとフォーカスが元の欄に戻り、IME がそこで取り出す)
    PcTrace.ev('pad', `send ${this.text.length} chars`);  // [PC-TRACE]
    PadOutbox.put(this.text).catch((e: Error) => {
      console.error('shuntiIME pad put error', JSON.stringify(e));
    }).finally(() => { this.close(); });
  }

  private close(): void {
    this.context().terminateSelf().catch((e: Error) => {
      console.error('shuntiIME pad terminate error', JSON.stringify(e));
    });
  }

  build() {
    Column({ space: 8 }) {
      Text('Android アプリに送る文章（Enter で送る・Shift+Enter で改行・Esc でやめる）')
        .fontFamily(JP_FONT_FAMILY)
        .fontSize(13)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .width('100%')

      TextArea({ text: this.text, placeholder: 'ここに打つ' })
        .fontFamily(JP_FONT_FAMILY)
        .fontSize(18)
        .layoutWeight(1)
        .width('100%')
        .defaultFocus(true)
        .onChange((v: string) => { this.text = v; })
        .onKeyEvent((e: KeyEvent) => {
          if (e.type !== KeyType.Down) { return; }
          // Enter で送る (変換中の Enter は IME が確定に使うのでここへは来ない)。Shift+Enter は改行
          if (e.keyCode === KeyCode.KEYCODE_ENTER && e.getModifierKeyState?.(['Shift']) !== true) {
            e.stopPropagation();
            this.send();
          } else if (e.keyCode === KeyCode.KEYCODE_ESCAPE) {
            this.close();
          }
        })

      Row({ space: 8 }) {
        Blank()
        Button('やめる')
          .fontFamily(JP_FONT_FAMILY)
          .type(ButtonType.Capsule)
          .backgroundColor($r('sys.color.ohos_id_color_button_normal'))
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .onClick(() => { this.close(); })
        Button('送る')
          .fontFamily(JP_FONT_FAMILY)
          .type(ButtonType.Capsule)
          .onClick(() => { this.send(); })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor($r('sys.color.ohos_id_color_background'))
  }
}
